public with sharing class OrderCreationFlowAction {
    public class Request {
        @InvocableVariable(required=true label='Customer')
        public Id customerId;

        @InvocableVariable(required=true label='Product')
        public Id productId;

        @InvocableVariable(required=true label='Quantity')
        public Decimal quantity;

        @InvocableVariable(label='Partner Discount Code')
        public String discountCode;
    }

    public class Result {
        @InvocableVariable(label='Created Order ID')
        public Id orderId;
    }

    @InvocableMethod(
        label='Create Customer Order'
        description='Creates and submits one customer order for a product and quantity, with an optional already-approved partner discount code. Customer orders proceed through inventory processing without waiting for discount approval.'
    )
    public static List<Result> createOrders(List<Request> requests) {
        List<Result> results = new List<Result>();
        if (requests == null || requests.isEmpty()) return results;

        if (!Schema.sObjectType.Customer__c.isAccessible()
            || !Schema.sObjectType.Product__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Unit_Price__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Active__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Customer__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Date__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Status__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Inventory_Source__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Sales_Order__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Product__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Quantity__c.isCreateable()) {
            throw new FlowActionException('You do not have permission to create customer orders.');
        }

        Set<Id> customerIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        Set<String> discountCodes = new Set<String>();
        for (Request request : requests) {
            if (request == null || request.customerId == null || request.productId == null
                || request.quantity == null || request.quantity <= 0) {
                throw new FlowActionException('Each order needs a customer, a product, and a quantity greater than zero.');
            }
            customerIds.add(request.customerId);
            productIds.add(request.productId);
            if (String.isNotBlank(request.discountCode)) {
                discountCodes.add(request.discountCode.trim().toUpperCase());
            }
        }

        if (!discountCodes.isEmpty() && (
            !Schema.sObjectType.Partner__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.fields.Partner__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Discount_Code__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Discount_Percent__c.isCreateable()
        )) {
            throw new FlowActionException('You do not have permission to apply partner discount codes.');
        }

        Map<Id, Customer__c> customersById = new Map<Id, Customer__c>([
            SELECT Id FROM Customer__c WHERE Id IN :customerIds WITH USER_MODE
        ]);
        Map<Id, Product__c> productsById = new Map<Id, Product__c>([
            SELECT Id, Name, Active__c, Partner__c FROM Product__c WHERE Id IN :productIds WITH USER_MODE
        ]);
        Map<String, Partner__c> partnersByCode = new Map<String, Partner__c>();
        Set<String> duplicateCodes = new Set<String>();
        if (!discountCodes.isEmpty()) {
            for (Partner__c partner : [
                SELECT Id, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Active__c
                FROM Partner__c
                WHERE Discount_Code__c IN :discountCodes
                WITH USER_MODE
            ]) {
                String code = partner.Discount_Code__c == null ? null : partner.Discount_Code__c.trim().toUpperCase();
                if (code == null) continue;
                if (partnersByCode.containsKey(code)) duplicateCodes.add(code);
                else partnersByCode.put(code, partner);
            }
        }

        List<Sales_Order__c> orders = new List<Sales_Order__c>();
        for (Request request : requests) {
            if (!customersById.containsKey(request.customerId)) {
                throw new FlowActionException('A selected customer is unavailable.');
            }
            Product__c product = productsById.get(request.productId);
            if (product == null) throw new FlowActionException('A selected product is unavailable.');
            if (product.Active__c != true) throw new FlowActionException(product.Name + ' is inactive.');

            Partner__c partner = null;
            String normalizedCode = String.isBlank(request.discountCode) ? null : request.discountCode.trim().toUpperCase();
            if (normalizedCode != null) {
                if (duplicateCodes.contains(normalizedCode) || !partnersByCode.containsKey(normalizedCode)) {
                    throw new FlowActionException('The partner discount code ' + normalizedCode + ' is invalid.');
                }
                partner = partnersByCode.get(normalizedCode);
                if (partner.Active__c != true) throw new FlowActionException('The partner discount code ' + normalizedCode + ' is inactive.');
                if (partner.Approval_Status__c == 'Pending') {
                    throw new FlowActionException('The partner discount code ' + normalizedCode + ' is awaiting approval. Please try again later.');
                }
                if (partner.Approval_Status__c == 'Rejected') {
                    throw new FlowActionException('The partner discount code ' + normalizedCode + ' was not approved.');
                }
                if (partner.Discount_Percent__c != null
                    && partner.Discount_Percent__c > 40
                    && partner.Approval_Status__c != 'Approved') {
                    throw new FlowActionException('The partner discount code ' + normalizedCode + ' is awaiting approval. Please try again later.');
                }
                if (partner.Approval_Status__c != 'Approved' && partner.Approval_Status__c != 'Not Required') {
                    throw new FlowActionException('The partner discount code ' + normalizedCode + ' was not approved.');
                }
                if (product.Partner__c != null && product.Partner__c != partner.Id) {
                    throw new FlowActionException('The discount code ' + normalizedCode + ' does not apply to ' + product.Name + '.');
                }
            }

            orders.add(new Sales_Order__c(
                Customer__c=request.customerId,
                Order_Date__c=Date.today(),
                Order_Status__c='Draft',
                Inventory_Source__c='Global_Product_Inventory',
                Partner__c=partner == null ? null : partner.Id,
                Discount_Code__c=partner == null ? null : normalizedCode,
                Discount_Percent__c=partner == null ? 0 : (partner.Discount_Percent__c == null ? 0 : partner.Discount_Percent__c)
            ));
        }

        insert as user orders;

        List<Order_Item__c> items = new List<Order_Item__c>();
        for (Integer i = 0; i < requests.size(); i++) {
            Request request = requests[i];
            items.add(new Order_Item__c(
                Sales_Order__c=orders[i].Id,
                Product__c=request.productId,
                Quantity__c=request.quantity
            ));
        }
        insert as user items;

        for (Sales_Order__c orderRecord : orders) orderRecord.Order_Status__c='Submitted';
        update as user orders;

        for (Sales_Order__c orderRecord : orders) {
            Result result = new Result();
            result.orderId = orderRecord.Id;
            results.add(result);
        }
        return results;
    }

    public class FlowActionException extends Exception {}
}
