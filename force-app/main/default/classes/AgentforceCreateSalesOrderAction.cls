public with sharing class AgentforceCreateSalesOrderAction {
    public class Request {
        @InvocableVariable(required=true label='Customer Email' description='Exact email address on the Salesforce customer record.')
        public String customerEmail;

        @InvocableVariable(required=true label='Product Code' description='Exact active Salesforce product code.')
        public String productCode;

        @InvocableVariable(required=true label='Quantity' description='Number of units to order; must be greater than zero.')
        public Decimal quantity;
    }

    public class Response {
        @InvocableVariable(label='Sales Order ID' description='Salesforce ID of the created Sales Order.')
        public Id orderId;

        @InvocableVariable(label='Result' description='Salesforce order creation result.')
        public String message;
    }

    @InvocableMethod(
        label='Create Salesforce Sales Order'
        description='Creates and submits a Salesforce sales order after the employee confirms the customer email, product code, and quantity. Uses standard Salesforce approval and inventory processing.'
    )
    public static List<Response> createOrders(List<Request> requests) {
        List<Response> responses = new List<Response>();
        if (requests == null || requests.isEmpty()) return responses;

        List<OrderCreationFlowAction.Request> orderRequests = new List<OrderCreationFlowAction.Request>();
        for (Request request : requests) {
            if (request == null || String.isBlank(request.customerEmail)
                || String.isBlank(request.productCode) || request.quantity == null || request.quantity <= 0) {
                throw new OrderCreationFlowAction.FlowActionException(
                    'Provide the customer email, exact product code, and a quantity greater than zero.'
                );
            }
        }

        Set<String> customerEmails = new Set<String>();
        Set<String> productCodes = new Set<String>();
        for (Request request : requests) {
            customerEmails.add(request.customerEmail.trim());
            productCodes.add(request.productCode.trim());
        }

        Map<String, List<Customer__c>> customersByEmail = new Map<String, List<Customer__c>>();
        for (Customer__c customer : [
            SELECT Id, Email__c FROM Customer__c WHERE Email__c IN :customerEmails WITH USER_MODE
        ]) {
            String emailKey = customer.Email__c == null ? null : customer.Email__c.toLowerCase();
            if (emailKey == null) continue;
            if (!customersByEmail.containsKey(emailKey)) customersByEmail.put(emailKey, new List<Customer__c>());
            customersByEmail.get(emailKey).add(customer);
        }

        Map<String, List<Product__c>> productsByCode = new Map<String, List<Product__c>>();
        for (Product__c product : [
            SELECT Id, Product_Code__c FROM Product__c
            WHERE Active__c = true AND Product_Code__c IN :productCodes WITH USER_MODE
        ]) {
            String codeKey = product.Product_Code__c == null ? null : product.Product_Code__c.toUpperCase();
            if (codeKey == null) continue;
            if (!productsByCode.containsKey(codeKey)) productsByCode.put(codeKey, new List<Product__c>());
            productsByCode.get(codeKey).add(product);
        }

        for (Request request : requests) {
            String emailKey = request.customerEmail.trim().toLowerCase();
            List<Customer__c> customers = customersByEmail.get(emailKey);
            if (customers == null || customers.isEmpty()) {
                throw new OrderCreationFlowAction.FlowActionException('No Salesforce customer matched that email. Check the address and try again.');
            }
            if (customers.size() > 1) {
                throw new OrderCreationFlowAction.FlowActionException('More than one Salesforce customer matched that email. Ask an administrator to resolve the duplicate before ordering.');
            }

            String codeKey = request.productCode.trim().toUpperCase();
            List<Product__c> products = productsByCode.get(codeKey);
            if (products == null || products.isEmpty()) {
                throw new OrderCreationFlowAction.FlowActionException('No active Salesforce product matched that code. Check the code and try again.');
            }
            if (products.size() > 1) {
                throw new OrderCreationFlowAction.FlowActionException('More than one active Salesforce product matched that code. Ask an administrator to resolve the duplicate before ordering.');
            }

            OrderCreationFlowAction.Request orderRequest = new OrderCreationFlowAction.Request();
            orderRequest.customerId = customers[0].Id;
            orderRequest.productId = products[0].Id;
            orderRequest.quantity = request.quantity;
            orderRequests.add(orderRequest);
        }

        List<OrderCreationFlowAction.Result> createdOrders = OrderCreationFlowAction.createOrders(orderRequests);
        for (OrderCreationFlowAction.Result createdOrder : createdOrders) {
            Response response = new Response();
            response.orderId = createdOrder.orderId;
            response.message = 'Salesforce sales order created and submitted. Salesforce approval and inventory rules determine its next status.';
            responses.add(response);
        }
        return responses;
    }
}
