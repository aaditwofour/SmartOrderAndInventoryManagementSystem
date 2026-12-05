@IsTest
private class OrderAssistantLookupActionTest {
    @IsTest static void executesReadOnlyLookupTypes() {
        Product__c product = new Product__c(
            Name='Assistant Lookup Laptop', Product_Code__c='ASST-LAP',
            Unit_Price__c=400, Available_Quantity__c=3, Reorder_Level__c=5, Active__c=true
        );
        insert product;
        Partner__c seller = new Partner__c(Name='Assistant Seller', Active__c=true);
        insert seller;
        insert new Partner_Product__c(
            Partner__c=seller.Id, Product__c=product.Id, Selling_Price__c=375,
            Available_Stock__c=4, Reorder_Level__c=1, Partner_SKU__c='ASST-SELLER-LAP', Is_Active__c=true
        );
        Customer__c customer = new Customer__c(Name='Assistant Lookup Customer', Email__c='assistant@example.test');
        insert customer;
        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(),
            Order_Status__c='Draft', Discount_Percent__c=0
        );
        insert orderRecord;
        Partner__c pendingPartner = new Partner__c(
            Name='Assistant Approval Partner', Discount_Code__c='ASST50', Discount_Percent__c=50
        );
        insert pendingPartner;
        Product__c approvalProduct = new Product__c(
            Name='Assistant Approval Product', Product_Code__c='ASST-APR',
            Unit_Price__c=60000, Available_Quantity__c=10, Reorder_Level__c=1, Active__c=true
        );
        insert approvalProduct;
        insert new Order_Item__c(Sales_Order__c=orderRecord.Id, Product__c=approvalProduct.Id, Quantity__c=2);
        orderRecord.Order_Status__c='Submitted';
        update orderRecord;
        orderRecord = [SELECT Id, Name, Order_Status__c, Approval_Status__c FROM Sales_Order__c WHERE Id=:orderRecord.Id];
        System.assertEquals('Not Required', orderRecord.Approval_Status__c, 'Customer orders should not wait for partner discount approval.');
        System.assertEquals('Processing', orderRecord.Order_Status__c);
        Invoice__c invoiceRecord = new Invoice__c(
            Sales_Order__c=orderRecord.Id, External_Invoice_ID__c='EXT-INV-ASYNC-1',
            Sync_Status__c='Synced', Invoice_Amount__c=800, Invoice_Date__c=Date.today()
        );
        insert invoiceRecord;

        List<OrderAssistantLookupAction.Request> requests = new List<OrderAssistantLookupAction.Request>();
        for (String lookupType : new List<String>{'CHECK_STOCK', 'PENDING_APPROVALS', 'ORDER_DETAILS', 'INVOICE_STATUS'}) {
            OrderAssistantLookupAction.Request request = new OrderAssistantLookupAction.Request();
            request.lookupType=lookupType;
            request.lookupValue=lookupType == 'CHECK_STOCK' ? 'ASST-LAP'
                : lookupType == 'ORDER_DETAILS' ? orderRecord.Name
                : lookupType == 'INVOICE_STATUS' ? 'EXT-INV-ASYNC-1' : null;
            requests.add(request);
        }

        List<OrderAssistantLookupAction.Response> results=OrderAssistantLookupAction.execute(requests);
        System.assertEquals(4, results.size());
        System.assert(results[0].resultText.contains('3 available'), results[0].resultText);
        System.assert(results[0].resultText.contains('Partner offer from Assistant Seller: 375.00, 4 available, SKU ASST-SELLER-LAP'), results[0].resultText);
        System.assert(results[1].resultText.contains('ASST50'), results[1].resultText);
        System.assert(results[2].resultText.contains('Processing'), results[2].resultText);
        System.assert(results[3].resultText.contains('EXT-INV-ASYNC-1'), results[3].resultText);

        OrderAssistantLookupAction.Request authorized = new OrderAssistantLookupAction.Request();
        authorized.lookupType='ORDER_DETAILS';
        authorized.lookupValue=orderRecord.Name;
        authorized.customerEmail='assistant@example.test';
        OrderAssistantLookupAction.Request unauthorized = new OrderAssistantLookupAction.Request();
        unauthorized.lookupType='ORDER_DETAILS';
        unauthorized.lookupValue=orderRecord.Name;
        unauthorized.customerEmail='other@example.test';
        List<OrderAssistantLookupAction.Response> customerResults = OrderAssistantLookupAction.execute(
            new List<OrderAssistantLookupAction.Request>{authorized, unauthorized}
        );
        System.assert(customerResults[0].resultText.contains('Processing'));
        System.assert(customerResults[1].resultText.contains('No matching order'));
    }

    @IsTest static void asksForMissingAndValidLookupType() {
        OrderAssistantLookupAction.Request missingType = new OrderAssistantLookupAction.Request();
        OrderAssistantLookupAction.Request unsupportedType = new OrderAssistantLookupAction.Request();
        unsupportedType.lookupType='DELETE_RECORD';

        List<OrderAssistantLookupAction.Response> results = OrderAssistantLookupAction.execute(
            new List<OrderAssistantLookupAction.Request>{missingType, unsupportedType}
        );

        System.assert(results[0].resultText.contains('Choose a lookup type'));
        System.assert(results[1].resultText.contains('Unsupported lookup type'));
    }
}
