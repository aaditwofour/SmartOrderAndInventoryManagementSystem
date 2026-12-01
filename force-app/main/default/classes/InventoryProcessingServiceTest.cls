@IsTest
private class InventoryProcessingServiceTest {
    private static Product__c makeProduct(String name, Decimal price, Decimal stock) {
        Product__c product = new Product__c(
            Name=name,
            Product_Code__c=name.left(3).toUpperCase(),
            Unit_Price__c=price,
            Available_Quantity__c=stock,
            Reorder_Level__c=1,
            Active__c=true
        );
        insert product;
        return product;
    }

    private static Sales_Order__c makeOrder(Product__c product, Decimal quantity) {
        return makeOrder(product, quantity, null);
    }

    private static Sales_Order__c makeOrder(Product__c product, Decimal quantity, Decimal discountPercent) {
        Customer__c customer = new Customer__c(Name='Test Customer');
        insert customer;
        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id,
            Order_Date__c=Date.today(),
            Order_Status__c='Draft',
            Discount_Percent__c=discountPercent
        );
        insert orderRecord;
        insert new Order_Item__c(
            Sales_Order__c=orderRecord.Id,
            Product__c=product.Id,
            Quantity__c=quantity
        );
        return orderRecord;
    }

    @IsTest static void lowValueOrderSnapshotsPriceAndDeductsStockOnce() {
        Product__c product = makeProduct('Mouse', 800, 10);
        Sales_Order__c orderRecord = makeOrder(product, 2);
        Order_Item__c item = [SELECT Unit_Price__c, Line_Total__c FROM Order_Item__c WHERE Sales_Order__c=:orderRecord.Id];
        System.assertEquals(800, item.Unit_Price__c, 'Unit price is captured from the product.');
        System.assertEquals(1600, item.Line_Total__c);
        product.Unit_Price__c=999;
        update product;
        item = [SELECT Unit_Price__c, Line_Total__c FROM Order_Item__c WHERE Sales_Order__c=:orderRecord.Id];
        System.assertEquals(800, item.Unit_Price__c, 'A later product price change must not change the order snapshot.');
        System.assertEquals(1600, item.Line_Total__c);
        System.assertEquals(1600, [SELECT Discounted_Line_Total__c FROM Order_Item__c WHERE Sales_Order__c=:orderRecord.Id].Discounted_Line_Total__c);

        Test.startTest();
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;
        Test.stopTest();

        Sales_Order__c processed = [SELECT Order_Status__c, Approval_Status__c, Inventory_Processed__c FROM Sales_Order__c WHERE Id=:orderRecord.Id];
        Product__c updatedProduct = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals('Processing', processed.Order_Status__c);
        System.assertEquals(true, processed.Inventory_Processed__c);
        System.assertEquals(8, updatedProduct.Available_Quantity__c);

        update processed;
        updatedProduct = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals(8, updatedProduct.Available_Quantity__c, 'A second update must not deduct stock again.');
    }

    @IsTest static void discountAbove40PercentDoesNotDelayCustomerOrder() {
        Product__c product = makeProduct('Laptop', 55000, 10);
        Sales_Order__c orderRecord = makeOrder(product, 2, 50);
        orderRecord.Discount_Code__c='TEST50';
        Test.startTest();
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;
        Test.stopTest();

        Sales_Order__c processed = [SELECT Order_Status__c, Approval_Status__c, Inventory_Processed__c FROM Sales_Order__c WHERE Id=:orderRecord.Id];
        System.assertEquals('Processing', processed.Order_Status__c);
        System.assertEquals('Not Required', processed.Approval_Status__c);
        System.assertEquals(true, processed.Inventory_Processed__c);
        System.assertEquals(55000, [SELECT Order_Total__c FROM Sales_Order__c WHERE Id=:orderRecord.Id].Order_Total__c,
            'The 50% partner discount is reflected in the submitted order total.');
        System.assertEquals(0, [SELECT count() FROM ProcessInstance WHERE TargetObjectId=:orderRecord.Id AND Status='Pending']);
        Product__c updatedProduct = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals(8, updatedProduct.Available_Quantity__c, 'Inventory processes as soon as the order is submitted.');
    }

    @IsTest static void highPartnerDiscountWaitsForApprovalInsteadOfItsOrders() {
        Partner__c partner = new Partner__c(
            Name='Business Partner', Discount_Code__c='PARTNER46', Discount_Percent__c=46
        );
        Test.startTest();
        insert partner;
        Test.stopTest();

        partner = [SELECT Approval_Status__c FROM Partner__c WHERE Id=:partner.Id];
        System.assertEquals('Pending', partner.Approval_Status__c);
        ProcessInstanceWorkitem pending = [SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId=:partner.Id LIMIT 1];
        Approval.ProcessWorkitemRequest approvalRequest = new Approval.ProcessWorkitemRequest();
        approvalRequest.setWorkitemId(pending.Id);
        approvalRequest.setAction('Approve');
        approvalRequest.setComments('Partner discount approved for test.');
        Approval.ProcessResult approvalResult = Approval.process(approvalRequest);

        System.assertEquals(true, approvalResult.isSuccess());
        Partner__c approved = [SELECT Approval_Status__c FROM Partner__c WHERE Id=:partner.Id];
        System.assertEquals('Approved', approved.Approval_Status__c);
    }

    @IsTest static void rejectsInvalidOrderSubmissionAndProcessedOrderEdits() {
        Customer__c customer = new Customer__c(Name='Empty Order Customer');
        insert customer;
        Sales_Order__c emptyOrder = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(), Order_Status__c='Draft'
        );
        insert emptyOrder;
        emptyOrder.Order_Status__c='Submitted';
        Database.SaveResult emptyResult = Database.update(emptyOrder, false);
        System.assertEquals(false, emptyResult.isSuccess(), 'An empty order cannot be submitted.');

        Product__c product = makeProduct('Guarded Item', 100, 8);
        Sales_Order__c discountedOrder = makeOrder(product, 1);
        discountedOrder.Discount_Percent__c=10;
        discountedOrder.Order_Status__c='Submitted';
        Database.SaveResult discountResult = Database.update(discountedOrder, false);
        System.assertEquals(false, discountResult.isSuccess(), 'Discount changes must be saved before submission.');

        Sales_Order__c processedOrder = makeOrder(product, 1);
        processedOrder.Order_Status__c='Submitted';
        update processedOrder;
        processedOrder = [SELECT Id, Order_Status__c, Inventory_Processed__c FROM Sales_Order__c WHERE Id=:processedOrder.Id];
        processedOrder.Order_Status__c='Completed';
        processedOrder.Inventory_Processed__c=false;
        Database.SaveResult processedResult = Database.update(processedOrder, false);
        System.assertEquals(false, processedResult.isSuccess(), 'Processed inventory and status cannot be reset directly.');
    }

    @IsTest static void legacyOrderApprovalDecisionNotifiesCustomer() {
        Customer__c customer = new Customer__c(Name='Legacy Approval Customer', Email__c='legacy@example.test');
        insert customer;
        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(), Order_Status__c='Draft',
            Approval_Status__c='Pending'
        );
        insert orderRecord;

        Test.startTest();
        orderRecord.Approval_Status__c='Rejected';
        update orderRecord;
        Test.stopTest();

        System.assert(SalesOrderAutomationHandler.decisionEmailsBuilt > 0,
            'Existing pending order approvals still notify the customer when resolved.');
    }

    @IsTest static void insufficientStockRejectsWithoutDeduction() {
        Product__c product = makeProduct('Keyboard', 1500, 3);
        Sales_Order__c orderRecord = makeOrder(product, 4);
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;

        Sales_Order__c rejected = [SELECT Order_Status__c, Approval_Status__c, Inventory_Processed__c FROM Sales_Order__c WHERE Id=:orderRecord.Id];
        Product__c unchanged = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals('Rejected', rejected.Order_Status__c);
        System.assertEquals(false, rejected.Inventory_Processed__c);
        System.assertEquals(3, unchanged.Available_Quantity__c);
    }

    @IsTest static void submittingOrderSendsCustomerEmail() {
        Product__c product = makeProduct('Desk Lamp', 3200, 5);
        Sales_Order__c orderRecord = makeOrder(product, 1);
        Customer__c customer = [SELECT Id FROM Customer__c WHERE Id=:orderRecord.Customer__c];
        customer.Email__c='buyer@example.com';
        update customer;
        System.assertEquals('buyer@example.com', [SELECT Customer__r.Email__c FROM Sales_Order__c WHERE Id=:orderRecord.Id].Customer__r.Email__c,
            'The submitted order must point to a customer with a deliverable email address.');

        Test.startTest();
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;
        Test.stopTest();

        System.assertEquals(1, SalesOrderAutomationHandler.submissionEmailsBuilt, 'The submit transition should build one customer confirmation.');
        System.assertEquals(true, SalesOrderAutomationHandler.submissionEmailAccepted, 'Salesforce accepts the customer confirmation email.');
    }

    @IsTest static void orderCreatorCreatesAndSubmitsAnOrder() {
        Product__c product = makeProduct('Monitor', 12000, 5);
        Customer__c customer = new Customer__c(Name='Order Creator Customer');
        insert customer;
        OrderLineInput line = new OrderLineInput();
        line.productId=product.Id;
        line.quantity=2;

        Test.startTest();
        Id orderId = OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});
        Test.stopTest();

        Sales_Order__c orderRecord = [SELECT Order_Status__c, Inventory_Processed__c, Order_Total__c FROM Sales_Order__c WHERE Id=:orderId];
        Order_Item__c createdItem = [SELECT Unit_Price__c, Quantity__c FROM Order_Item__c WHERE Sales_Order__c=:orderId];
        Product__c updatedProduct = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];
        System.assertEquals('Processing', orderRecord.Order_Status__c);
        System.assertEquals(true, orderRecord.Inventory_Processed__c);
        System.assertEquals(24000, orderRecord.Order_Total__c);
        System.assertEquals(12000, createdItem.Unit_Price__c);
        System.assertEquals(3, updatedProduct.Available_Quantity__c);
    }

    @IsTest static void cancellingProcessedOrderRestoresInventoryOnce() {
        Product__c product = makeProduct('Webcam', 4500, 9);
        Sales_Order__c orderRecord = makeOrder(product, 3);
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;

        System.assertEquals(6, [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id].Available_Quantity__c);

        Test.startTest();
        orderRecord.Order_Status__c='Cancelled';
        update orderRecord;
        Test.stopTest();

        Sales_Order__c cancelled = [SELECT Order_Status__c, Inventory_Processed__c FROM Sales_Order__c WHERE Id=:orderRecord.Id];
        System.assertEquals('Cancelled', cancelled.Order_Status__c);
        System.assertEquals(false, cancelled.Inventory_Processed__c);
        System.assertEquals(9, [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id].Available_Quantity__c);

        update cancelled;
        System.assertEquals(9, [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id].Available_Quantity__c,
            'A follow-up update on a cancelled order must not restore inventory twice.');
    }

    @IsTest static void orderCreatorAppliesPartnerDiscountAndRejectsMismatchedPartner() {
        Partner__c north = new Partner__c(Name='North Partner', Discount_Code__c='NORTH10', Discount_Percent__c=10);
        Partner__c other = new Partner__c(Name='Other Partner', Discount_Code__c='OTHER20', Discount_Percent__c=20);
        insert new List<Partner__c>{north, other};

        Product__c northProduct = new Product__c(
            Name='Partner Headphones', Product_Code__c='PHD-1',
            Unit_Price__c=2000, Available_Quantity__c=5, Reorder_Level__c=1, Active__c=true, Partner__c=north.Id
        );
        insert northProduct;
        Customer__c customer = new Customer__c(Name='Partner Discount Customer');
        insert customer;

        List<PartnerDiscountOption> options = OrderCreationController.getPartnerDiscounts();
        System.assertEquals(2, options.size());

        OrderLineInput line = new OrderLineInput();
        line.productId=northProduct.Id;
        line.quantity=2;

        Test.startTest();
        Id orderId = OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line}, 'north10');
        Boolean rejectedMismatch = false;
        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line}, 'OTHER20');
        } catch (AuraHandledException expected) {
            rejectedMismatch = true;
        }
        Test.stopTest();

        Sales_Order__c created = [
            SELECT Partner__c, Discount_Code__c, Discount_Percent__c, Order_Total__c, Order_Status__c
            FROM Sales_Order__c WHERE Id=:orderId
        ];
        System.assertEquals(north.Id, created.Partner__c);
        System.assertEquals('NORTH10', created.Discount_Code__c);
        System.assertEquals(10, created.Discount_Percent__c);
        System.assertEquals(3600, created.Order_Total__c);
        System.assertEquals('Processing', created.Order_Status__c);
        System.assertEquals(true, rejectedMismatch);
    }
}
