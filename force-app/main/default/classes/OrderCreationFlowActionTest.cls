@IsTest
private class OrderCreationFlowActionTest {
    private static Product__c makeProduct(String name, Decimal price, Decimal quantity, Boolean active) {
        Product__c product = new Product__c(
            Name=name,
            Product_Code__c=name.left(3).toUpperCase(),
            Unit_Price__c=price,
            Available_Quantity__c=quantity,
            Reorder_Level__c=1,
            Active__c=active
        );
        insert product;
        return product;
    }

    private static OrderCreationFlowAction.Request makeRequest(Id customerId, Id productId, Decimal quantity) {
        OrderCreationFlowAction.Request request = new OrderCreationFlowAction.Request();
        request.customerId=customerId;
        request.productId=productId;
        request.quantity=quantity;
        return request;
    }

    @IsTest static void createsOrdersInBulkAndReturnsIds() {
        Customer__c customer = new Customer__c(Name='Flow Customer');
        insert customer;
        Product__c product = makeProduct('Flow Monitor', 1000, 10, true);
        List<OrderCreationFlowAction.Request> requests = new List<OrderCreationFlowAction.Request>{
            makeRequest(customer.Id, product.Id, 2),
            makeRequest(customer.Id, product.Id, 3)
        };

        Test.startTest();
        List<OrderCreationFlowAction.Result> results = OrderCreationFlowAction.createOrders(requests);
        Test.stopTest();

        System.assertEquals(2, results.size());
        System.assertNotEquals(null, results[0].orderId);
        System.assertNotEquals(null, results[1].orderId);
        List<Sales_Order__c> createdOrders = [
            SELECT Order_Status__c, Inventory_Processed__c, Order_Total__c
            FROM Sales_Order__c WHERE Id IN :new Set<Id>{results[0].orderId, results[1].orderId}
        ];
        System.assertEquals(2, createdOrders.size());
        Decimal totalAmount = 0;
        for (Sales_Order__c orderRecord : createdOrders) {
            System.assertEquals('Processing', orderRecord.Order_Status__c);
            System.assertEquals(true, orderRecord.Inventory_Processed__c);
            totalAmount += orderRecord.Order_Total__c;
        }
        System.assertEquals(5000, totalAmount);
        Product__c updatedProduct = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals(5, updatedProduct.Available_Quantity__c);
    }

    @IsTest static void rejectsInactiveProducts() {
        Customer__c customer = new Customer__c(Name='Inactive Flow Customer');
        insert customer;
        Product__c product = makeProduct('Inactive Item', 50, 2, false);

        try {
            OrderCreationFlowAction.createOrders(new List<OrderCreationFlowAction.Request>{
                makeRequest(customer.Id, product.Id, 1)
            });
            System.assert(false, 'Inactive products must not be ordered.');
        } catch (OrderCreationFlowAction.FlowActionException expected) {
            System.assert(expected.getMessage().contains('inactive'));
        }
    }

    @IsTest static void appliesPartnerDiscountAndRejectsInvalidCode() {
        Customer__c customer = new Customer__c(Name='Flow Discount Customer');
        insert customer;
        Partner__c partner = new Partner__c(Name='ValueHub', Discount_Code__c='VALUE30', Discount_Percent__c=30);
        insert partner;
        Product__c product = new Product__c(
            Name='Flow Keyboard', Product_Code__c='FKEY',
            Unit_Price__c=2000, Available_Quantity__c=6, Reorder_Level__c=1, Active__c=true, Partner__c=partner.Id
        );
        insert product;

        OrderCreationFlowAction.Request validRequest = makeRequest(customer.Id, product.Id, 2);
        validRequest.discountCode='value30';

        Test.startTest();
        List<OrderCreationFlowAction.Result> results = OrderCreationFlowAction.createOrders(
            new List<OrderCreationFlowAction.Request>{validRequest}
        );
        Test.stopTest();

        Sales_Order__c created = [
            SELECT Partner__c, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Order_Status__c, Order_Total__c
            FROM Sales_Order__c WHERE Id=:results[0].orderId
        ];
        System.assertEquals(partner.Id, created.Partner__c);
        System.assertEquals('VALUE30', created.Discount_Code__c);
        System.assertEquals(30, created.Discount_Percent__c);
        System.assertEquals('Not Required', created.Approval_Status__c);
        System.assertEquals('Processing', created.Order_Status__c);
        System.assertEquals(2800, created.Order_Total__c);

        OrderCreationFlowAction.Request invalidRequest = makeRequest(customer.Id, product.Id, 1);
        invalidRequest.discountCode='NO_SUCH_CODE';
        try {
            OrderCreationFlowAction.createOrders(new List<OrderCreationFlowAction.Request>{invalidRequest});
            System.assert(false, 'Invalid discount codes must be rejected.');
        } catch (OrderCreationFlowAction.FlowActionException expected) {
            System.assert(expected.getMessage().contains('invalid'));
        }
    }
}
