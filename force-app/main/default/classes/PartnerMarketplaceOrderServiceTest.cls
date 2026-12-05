@IsTest
private class PartnerMarketplaceOrderServiceTest {
    private static Customer__c makeCustomer() {
        Customer__c customer = new Customer__c(Name='Marketplace Customer', Email__c='marketplace@example.test');
        insert customer;
        return customer;
    }

    private static Product__c makeProduct(String code, Decimal globalStock) {
        Product__c product = new Product__c(
            Name='Marketplace ' + code, Product_Code__c=code, Unit_Price__c=999,
            Available_Quantity__c=globalStock, Reorder_Level__c=1, Active__c=true
        );
        insert product;
        return product;
    }

    private static Partner__c makePartner(String name, String code, Decimal discount) {
        Partner__c partner = new Partner__c(
            Name=name, Discount_Code__c=code, Discount_Percent__c=discount, Active__c=true
        );
        insert partner;
        return partner;
    }

    private static Partner_Product__c makeOffer(Partner__c partner, Product__c product, Decimal price, Decimal stock) {
        Partner_Product__c offer = new Partner_Product__c(
            Partner__c=partner.Id, Product__c=product.Id, Selling_Price__c=price,
            Available_Stock__c=stock, Is_Active__c=true
        );
        insert offer;
        return offer;
    }

    private static Id createMarketplaceOrder(Customer__c customer, Product__c product, Partner_Product__c offer, Decimal quantity, String code) {
        PartnerMarketplaceOrderService.LineInput line = new PartnerMarketplaceOrderService.LineInput();
        line.productId=product.Id;
        line.partnerProductId=offer.Id;
        line.quantity=quantity;
        return PartnerMarketplaceOrderService.createOrder(customer.Id, 'marketplace-test-' + String.valueOf(Crypto.getRandomLong()).replace('-', '0'), new List<PartnerMarketplaceOrderService.LineInput>{line}, code);
    }

    @IsTest static void createsOrderFromAuthoritativeOfferAndDeductsOnlyThatStock() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-LAP', 20);
        Partner__c north = makePartner('Northside', null, null);
        Partner__c value = makePartner('ValueHub', null, null);
        Partner_Product__c northOffer = makeOffer(north, product, 550, 10);
        Partner_Product__c valueOffer = makeOffer(value, product, 535, 5);

        Test.startTest();
        Id orderId = createMarketplaceOrder(customer, product, valueOffer, 2, null);
        Test.stopTest();

        Sales_Order__c orderRecord = [
            SELECT Order_Status__c, Inventory_Source__c, Inventory_Processed__c, Order_Total__c, Partner_Sellers__c
            FROM Sales_Order__c WHERE Id=:orderId
        ];
        Order_Item__c line = [
            SELECT Product__c, Partner__c, Partner_Product__c, Partner_Selling_Price__c, Unit_Price__c, Quantity__c
            FROM Order_Item__c WHERE Sales_Order__c=:orderId
        ];
        Partner_Product__c updatedValue = [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:valueOffer.Id];
        Partner_Product__c unchangedNorth = [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:northOffer.Id];
        Product__c unchangedGlobal = [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id];

        System.assertEquals('Partner_Product_Offers', orderRecord.Inventory_Source__c);
        System.assertEquals('ValueHub', orderRecord.Partner_Sellers__c);
        System.assertEquals('Processing', orderRecord.Order_Status__c);
        System.assertEquals(true, orderRecord.Inventory_Processed__c);
        System.assertEquals(1070, orderRecord.Order_Total__c);
        System.assertEquals(value.Id, line.Partner__c);
        System.assertEquals(valueOffer.Id, line.Partner_Product__c);
        System.assertEquals(535, line.Unit_Price__c, 'The price comes from the Salesforce offer, not the catalog or browser.');
        System.assertEquals(535, line.Partner_Selling_Price__c);
        System.assertEquals(2, line.Quantity__c);
        System.assertEquals(3, updatedValue.Available_Stock__c);
        System.assertEquals(10, unchangedNorth.Available_Stock__c);
        System.assertEquals(20, unchangedGlobal.Available_Quantity__c);

        InventoryProcessingService.processApprovedOrders(new Set<Id>{orderId});
        System.assertEquals(3, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:valueOffer.Id].Available_Stock__c,
            'Reprocessing cannot deduct a second time.');
    }

    @IsTest static void storesEveryDistinctSellerOnMultiPartnerOrder() {
        Customer__c customer = makeCustomer();
        Product__c headphones = makeProduct('MKT-MULTI-HDR', 10);
        Product__c keyboard = makeProduct('MKT-MULTI-KEY', 10);
        Partner__c north = makePartner('Northside Tech Store', null, null);
        Partner__c value = makePartner('ValueHub Electronics', null, null);
        Partner_Product__c valueHeadphones = makeOffer(value, headphones, 100, 5);
        Partner_Product__c northKeyboard = makeOffer(north, keyboard, 200, 5);

        PartnerMarketplaceOrderService.LineInput headphonesLine = new PartnerMarketplaceOrderService.LineInput();
        headphonesLine.productId=headphones.Id;
        headphonesLine.partnerProductId=valueHeadphones.Id;
        headphonesLine.quantity=1;
        PartnerMarketplaceOrderService.LineInput keyboardLine = new PartnerMarketplaceOrderService.LineInput();
        keyboardLine.productId=keyboard.Id;
        keyboardLine.partnerProductId=northKeyboard.Id;
        keyboardLine.quantity=1;

        Id orderId = PartnerMarketplaceOrderService.createOrder(customer.Id,
            'marketplace-multiple-sellers-test', new List<PartnerMarketplaceOrderService.LineInput>{headphonesLine, keyboardLine}, null);
        Sales_Order__c orderRecord = [SELECT Partner__c, Partner_Sellers__c FROM Sales_Order__c WHERE Id=:orderId];

        System.assertEquals(null, orderRecord.Partner__c, 'The lookup remains reserved for the discount partner.');
        System.assertEquals('Northside Tech Store; ValueHub Electronics', orderRecord.Partner_Sellers__c);
    }

    @IsTest static void repeatedCheckoutRequestDoesNotDeductStockTwice() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-IDEMPOTENT', 10);
        Partner__c partner = makePartner('Idempotent Seller', null, null);
        Partner_Product__c offer = makeOffer(partner, product, 100, 5);
        PartnerMarketplaceOrderService.LineInput line = new PartnerMarketplaceOrderService.LineInput();
        line.productId=product.Id;
        line.partnerProductId=offer.Id;
        line.quantity=2;
        String requestKey='marketplace-idempotent-test';

        Id firstOrder = PartnerMarketplaceOrderService.createOrder(customer.Id, requestKey, new List<PartnerMarketplaceOrderService.LineInput>{line}, null);
        Id retriedOrder = PartnerMarketplaceOrderService.createOrder(customer.Id, requestKey, new List<PartnerMarketplaceOrderService.LineInput>{line}, null);

        System.assertEquals(firstOrder, retriedOrder);
        System.assertEquals(3, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:offer.Id].Available_Stock__c);
        System.assertEquals(1, [SELECT COUNT() FROM Sales_Order__c WHERE Website_Order_ID__c=:requestKey]);
    }

    @IsTest static void createsIdempotentOrderFromGlobalInventoryWhenNoSellerOfferExists() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('GLOBAL-FALLBACK', 5);
        PartnerMarketplaceOrderService.LineInput line = new PartnerMarketplaceOrderService.LineInput();
        line.productId = product.Id;
        line.quantity = 2;
        String requestKey = 'global-fallback-test';

        Test.startTest();
        Id firstOrder = PartnerMarketplaceOrderService.createOrder(customer.Id, requestKey,
            new List<PartnerMarketplaceOrderService.LineInput>{line}, null);
        Id retriedOrder = PartnerMarketplaceOrderService.createOrder(customer.Id, requestKey,
            new List<PartnerMarketplaceOrderService.LineInput>{line}, null);
        Test.stopTest();

        Sales_Order__c orderRecord = [SELECT Inventory_Source__c, Order_Status__c, Inventory_Processed__c, Order_Total__c
            FROM Sales_Order__c WHERE Id=:firstOrder];
        Order_Item__c orderItem = [SELECT Product__c, Partner_Product__c, Unit_Price__c, Quantity__c
            FROM Order_Item__c WHERE Sales_Order__c=:firstOrder];
        System.assertEquals(firstOrder, retriedOrder);
        System.assertEquals('Global_Product_Inventory', orderRecord.Inventory_Source__c);
        System.assertEquals('Processing', orderRecord.Order_Status__c);
        System.assertEquals(true, orderRecord.Inventory_Processed__c);
        System.assertEquals(1998, orderRecord.Order_Total__c);
        System.assertEquals(product.Id, orderItem.Product__c);
        System.assertEquals(null, orderItem.Partner_Product__c);
        System.assertEquals(999, orderItem.Unit_Price__c);
        System.assertEquals(2, orderItem.Quantity__c);
        System.assertEquals(3, [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id].Available_Quantity__c);
        System.assertEquals(1, [SELECT COUNT() FROM Sales_Order__c WHERE Website_Order_ID__c=:requestKey]);
    }

    @IsTest static void rejectsInvalidOffersAndInsufficientStock() {
        Customer__c customer = makeCustomer();
        Product__c laptop = makeProduct('MKT-STOCK', 10);
        Product__c keyboard = makeProduct('MKT-KEY', 10);
        Partner__c partner = makePartner('Offer Seller', null, null);
        Partner_Product__c lowStockOffer = makeOffer(partner, laptop, 50, 1);
        Boolean insufficientRejected = false;
        try {
            createMarketplaceOrder(customer, laptop, lowStockOffer, 2, null);
        } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
            insufficientRejected = e.getMessage().contains('stock');
        }
        System.assertEquals(true, insufficientRejected);
        System.assertEquals(1, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:lowStockOffer.Id].Available_Stock__c);

        Boolean mismatchedProductRejected = false;
        try {
            createMarketplaceOrder(customer, keyboard, lowStockOffer, 1, null);
        } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
            mismatchedProductRejected = e.getMessage().contains('available');
        }
        System.assertEquals(true, mismatchedProductRejected);

        lowStockOffer.Is_Active__c=false;
        update lowStockOffer;
        Boolean inactiveRejected = false;
        try {
            createMarketplaceOrder(customer, laptop, lowStockOffer, 1, null);
        } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
            inactiveRejected = e.getMessage().contains('available');
        }
        System.assertEquals(true, inactiveRejected);
    }

    @IsTest static void restoresInventoryToSellerOfferWhenCancelled() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-CANCEL', 7);
        Partner__c partner = makePartner('Return Seller', null, null);
        Partner_Product__c offer = makeOffer(partner, product, 75, 4);
        Id orderId = createMarketplaceOrder(customer, product, offer, 2, null);
        System.assertEquals(2, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:offer.Id].Available_Stock__c);

        Sales_Order__c orderRecord = [SELECT Id, Order_Status__c FROM Sales_Order__c WHERE Id=:orderId];
        orderRecord.Order_Status__c='Cancelled';
        update orderRecord;

        System.assertEquals(4, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:offer.Id].Available_Stock__c);
        System.assertEquals(7, [SELECT Available_Quantity__c FROM Product__c WHERE Id=:product.Id].Available_Quantity__c);
        Sales_Order__c cancelled = [SELECT Inventory_Processed__c FROM Sales_Order__c WHERE Id=:orderId];
        System.assertEquals(false, cancelled.Inventory_Processed__c);
    }

    @IsTest static void discountCodeCannotApplyToAnotherSellerOffer() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-DISC', 4);
        Partner__c codeOwner = makePartner('North Discount Seller', 'NORTH10', 10);
        Partner__c otherSeller = makePartner('Other Seller', null, null);
        Partner_Product__c otherOffer = makeOffer(otherSeller, product, 90, 3);

        Boolean rejected = false;
        try {
            createMarketplaceOrder(customer, product, otherOffer, 1, 'NORTH10');
        } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
            rejected = e.getMessage().contains('does not belong');
        }
        System.assertEquals(true, rejected);
        System.assertEquals(3, [SELECT Available_Stock__c FROM Partner_Product__c WHERE Id=:otherOffer.Id].Available_Stock__c);
        System.assertEquals(true, codeOwner.Active__c);
    }

    @IsTest static void restEndpointCreatesMarketplaceOrder() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-API', 9);
        Partner__c partner = makePartner('API Seller', null, null);
        Partner_Product__c offer = makeOffer(partner, product, 77, 4);

        PartnerMarketplaceOrderApi.RequestBody body = new PartnerMarketplaceOrderApi.RequestBody();
        body.customerId = customer.Id;
        body.requestKey = 'marketplace-api-test-1';
        body.items = new List<PartnerMarketplaceOrderApi.LineInput>();
        PartnerMarketplaceOrderApi.LineInput input = new PartnerMarketplaceOrderApi.LineInput();
        input.productId = product.Id;
        input.partnerProductId = offer.Id;
        input.quantity = 1;
        body.items.add(input);
        RestRequest request = new RestRequest();
        request.requestBody = Blob.valueOf(JSON.serialize(body));
        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        Test.startTest();
        PartnerMarketplaceOrderApi.createOrder();
        Test.stopTest();

        System.assertEquals(201, response.statusCode);
        Map<String, Object> result = (Map<String, Object>)JSON.deserializeUntyped(response.responseBody.toString());
        System.assertNotEquals(null, result.get('orderId'));
        System.assertEquals('Processing', result.get('status'));
        System.assertEquals(77, (Decimal)result.get('total'));
    }

    @IsTest static void restEndpointReturnsBadRequestForMissingCustomer() {
        RestRequest request = new RestRequest();
        request.requestBody = Blob.valueOf('{"requestKey":"marketplace-api-invalid","items":[]}');
        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        PartnerMarketplaceOrderApi.createOrder();

        System.assertEquals(400, response.statusCode);
        System.assert(((Map<String, Object>)JSON.deserializeUntyped(response.responseBody.toString())).containsKey('error'));
    }

    @IsTest static void orderLineInputExposesPartnerOffer() {
        Product__c product = makeProduct('MKT-DTO', 3);
        Partner__c partner = makePartner('DTO Seller', null, null);
        Partner_Product__c offer = makeOffer(partner, product, 12, 2);
        OrderLineInput input = new OrderLineInput();
        input.productId = product.Id;
        input.partnerProductId = offer.Id;
        input.quantity = 2;
        System.assertEquals(product.Id, input.productId);
        System.assertEquals(offer.Id, input.partnerProductId);
        System.assertEquals(2, input.quantity);
    }

    @IsTest static void orderItemHandlerRejectsMissingMarketplaceOfferAndGlobalSellerOffer() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-HANDLER', 9);
        Partner__c partner = makePartner('Handler Seller', null, null);
        Partner_Product__c offer = makeOffer(partner, product, 77, 4);
        Sales_Order__c marketplaceOrder = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(), Order_Status__c='Draft',
            Inventory_Source__c='Partner_Product_Offers'
        );
        insert marketplaceOrder;
        Sales_Order__c globalOrder = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(), Order_Status__c='Draft',
            Inventory_Source__c='Global_Product_Inventory'
        );
        insert globalOrder;

        Order_Item__c missingOffer = new Order_Item__c(
            Sales_Order__c=marketplaceOrder.Id, Product__c=product.Id, Quantity__c=1
        );
        Order_Item__c wrongMode = new Order_Item__c(
            Sales_Order__c=globalOrder.Id, Product__c=product.Id,
            Partner_Product__c=offer.Id, Quantity__c=1
        );
        OrderItemHandler.beforeSave(new List<Order_Item__c>{missingOffer, wrongMode}, null);
        System.assert(missingOffer.hasErrors());
        System.assert(wrongMode.hasErrors());
    }

    @IsTest static void orderItemHandlerRejectsInvalidQuantity() {
        Customer__c customer = makeCustomer();
        Product__c product = makeProduct('MKT-QUANTITY', 2);
        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id, Order_Date__c=Date.today(), Order_Status__c='Draft',
            Inventory_Source__c='Global_Product_Inventory'
        );
        insert orderRecord;
        Order_Item__c invalidLine = new Order_Item__c(
            Sales_Order__c=orderRecord.Id, Product__c=product.Id, Quantity__c=0
        );
        OrderItemHandler.beforeSave(new List<Order_Item__c>{invalidLine}, null);
        System.assert(invalidLine.hasErrors());
    }
}
