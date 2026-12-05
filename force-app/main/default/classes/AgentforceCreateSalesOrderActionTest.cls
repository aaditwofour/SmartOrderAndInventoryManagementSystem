@IsTest
private class AgentforceCreateSalesOrderActionTest {
    @IsTest static void createsConfirmedSalesOrderThroughExistingFlowAction() {
        Customer__c customer = new Customer__c(Name='Agentforce Buyer', Email__c='agentforce.buyer@example.test');
        insert customer;
        Product__c product = new Product__c(
            Name='Agentforce Order Product', Product_Code__c='AFORDER1', Unit_Price__c=125,
            Available_Quantity__c=5, Reorder_Level__c=1, Active__c=true
        );
        insert product;
        AgentforceCreateSalesOrderAction.Request request = new AgentforceCreateSalesOrderAction.Request();
        request.customerEmail=customer.Email__c;
        request.productCode=product.Product_Code__c;
        request.quantity=2;

        Test.startTest();
        List<AgentforceCreateSalesOrderAction.Response> results = AgentforceCreateSalesOrderAction.createOrders(
            new List<AgentforceCreateSalesOrderAction.Request>{request}
        );
        Test.stopTest();

        System.assertEquals(1, results.size());
        System.assertNotEquals(null, results[0].orderId);
        System.assert(results[0].message.contains('Salesforce sales order created'));
        Sales_Order__c orderRecord = [SELECT Order_Status__c, Inventory_Source__c, Inventory_Processed__c, Order_Total__c FROM Sales_Order__c WHERE Id=:results[0].orderId];
        System.assertEquals('Processing', orderRecord.Order_Status__c);
        System.assertEquals('Global_Product_Inventory', orderRecord.Inventory_Source__c);
        System.assertEquals(true, orderRecord.Inventory_Processed__c);
        System.assertEquals(250, orderRecord.Order_Total__c);
    }

    @IsTest static void rejectsUnmatchedCustomerAndInvalidInput() {
        AgentforceCreateSalesOrderAction.Request invalid = new AgentforceCreateSalesOrderAction.Request();
        try {
            AgentforceCreateSalesOrderAction.createOrders(new List<AgentforceCreateSalesOrderAction.Request>{invalid});
            System.assert(false, 'Missing order details should be rejected.');
        } catch (OrderCreationFlowAction.FlowActionException e) {
            System.assert(e.getMessage().contains('Provide the customer email'));
        }

        Product__c product = new Product__c(
            Name='Agentforce Missing Buyer Product', Product_Code__c='AFORDER2', Unit_Price__c=50,
            Available_Quantity__c=5, Reorder_Level__c=1, Active__c=true
        );
        insert product;
        AgentforceCreateSalesOrderAction.Request unmatched = new AgentforceCreateSalesOrderAction.Request();
        unmatched.customerEmail='missing@example.test';
        unmatched.productCode=product.Product_Code__c;
        unmatched.quantity=1;
        try {
            AgentforceCreateSalesOrderAction.createOrders(new List<AgentforceCreateSalesOrderAction.Request>{unmatched});
            System.assert(false, 'Unmatched customers should be rejected.');
        } catch (OrderCreationFlowAction.FlowActionException e) {
            System.assert(e.getMessage().contains('No Salesforce customer matched'));
        }
    }

    @IsTest static void rejectsMissingAndInactiveProducts() {
        Customer__c customer = new Customer__c(Name='Agentforce Inactive Buyer', Email__c='inactive.buyer@example.test');
        insert customer;
        Product__c product = new Product__c(
            Name='Agentforce Inactive Product', Product_Code__c='AFORDER3', Unit_Price__c=50,
            Available_Quantity__c=5, Reorder_Level__c=1, Active__c=false
        );
        insert product;
        AgentforceCreateSalesOrderAction.Request request = new AgentforceCreateSalesOrderAction.Request();
        request.customerEmail=customer.Email__c;
        request.productCode='NO-SUCH-PRODUCT';
        request.quantity=1;
        try {
            AgentforceCreateSalesOrderAction.createOrders(new List<AgentforceCreateSalesOrderAction.Request>{request});
            System.assert(false, 'Missing product should be rejected.');
        } catch (OrderCreationFlowAction.FlowActionException e) {
            System.assert(e.getMessage().contains('No active Salesforce product'));
        }
        request.productCode=product.Product_Code__c;
        try {
            AgentforceCreateSalesOrderAction.createOrders(new List<AgentforceCreateSalesOrderAction.Request>{request});
            System.assert(false, 'Inactive product should be rejected.');
        } catch (OrderCreationFlowAction.FlowActionException e) {
            System.assert(e.getMessage().contains('No active Salesforce product'));
        }
    }
}
