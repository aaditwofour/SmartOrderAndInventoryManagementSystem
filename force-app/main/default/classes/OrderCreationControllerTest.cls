@IsTest
private class OrderCreationControllerTest {
    private static Product__c makeProduct(String name, Decimal price, Decimal stock, Boolean active) {
        Product__c product = new Product__c(
            Name=name,
            Product_Code__c=name.left(3).toUpperCase(),
            Unit_Price__c=price,
            Available_Quantity__c=stock,
            Reorder_Level__c=1,
            Active__c=active
        );
        insert product;
        return product;
    }

    private static OrderLineInput makeLine(Id productId, Decimal quantity) {
        OrderLineInput line = new OrderLineInput();
        line.productId = productId;
        line.quantity = quantity;
        return line;
    }

    @TestSetup static void setupData() {
        Customer__c customer = new Customer__c(Name='Test Customer', Email__c='test@example.com');
        insert customer;
    }

    @IsTest static void createOrderRequiresCustomer() {
        Product__c product = makeProduct('Widget', 100, 10, true);
        OrderLineInput line = makeLine(product.Id, 1);

        try {
            OrderCreationController.createOrder(null, new List<OrderLineInput>{line});
            System.assert(false, 'Should throw exception for null customer');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Select a customer'));
        }
    }

    @IsTest static void createOrderRequiresAtLeastOneLine() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>());
            System.assert(false, 'Should throw exception for empty lines');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Add at least one product'));
        }

        try {
            OrderCreationController.createOrder(customer.Id, null);
            System.assert(false, 'Should throw exception for null lines');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Add at least one product'));
        }
    }

    @IsTest static void createOrderRequiresValidProduct() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        OrderLineInput line = makeLine(null, 1);

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});
            System.assert(false, 'Should throw exception for null product');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Each order line needs a product'));
        }
    }

    @IsTest static void createOrderRequiresPositiveQuantity() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        Product__c product = makeProduct('Widget', 100, 10, true);
        OrderLineInput line = makeLine(product.Id, 0);

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});
            System.assert(false, 'Should throw exception for zero quantity');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('quantity greater than zero'));
        }

        line.quantity = -1;
        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});
            System.assert(false, 'Should throw exception for negative quantity');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('quantity greater than zero'));
        }
    }

    @IsTest static void createOrderRejectsInactiveProduct() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        Product__c product = makeProduct('Inactive Widget', 100, 10, false);
        OrderLineInput line = makeLine(product.Id, 1);

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});
            System.assert(false, 'Should throw exception for inactive product');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('is inactive'));
        }
    }

    @IsTest static void createOrderRejectsInvalidDiscountCode() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        Product__c product = makeProduct('Widget', 100, 10, true);
        OrderLineInput line = makeLine(product.Id, 1);

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line}, 'INVALID_CODE');
            System.assert(false, 'Should throw exception for invalid discount code');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('invalid'));
        }
    }

    @IsTest static void createOrderRejectsMismatchedPartner() {
        Partner__c partner1 = new Partner__c(Name='Partner 1', Discount_Code__c='CODE10', Discount_Percent__c=10);
        Partner__c partner2 = new Partner__c(Name='Partner 2', Discount_Code__c='CODE20', Discount_Percent__c=20);
        insert new List<Partner__c>{partner1, partner2};

        Product__c product1 = new Product__c(
            Name='Partner Product', Product_Code__c='PWP-1',
            Unit_Price__c=2000, Available_Quantity__c=5, Reorder_Level__c=1, Active__c=true, Partner__c=partner1.Id
        );
        insert product1;

        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        OrderLineInput line = makeLine(product1.Id, 1);

        try {
            OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line}, 'CODE20');
            System.assert(false, 'Should throw exception for mismatched partner');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('does not apply to every product'));
        }
    }

    @IsTest static void getPartnerDiscountsReturnsOptions() {
        Partner__c partner = new Partner__c(Name='Test Partner', Discount_Code__c='TEST10', Discount_Percent__c=10);
        insert partner;

        Test.startTest();
        List<PartnerDiscountOption> options = OrderCreationController.getPartnerDiscounts();
        Test.stopTest();

        System.assertEquals(1, options.size());
        System.assertEquals('TEST10', options[0].discountCode);
        System.assertEquals(10, options[0].discountPercent);
    }

    @IsTest static void getProductOffersShowsStoreAndSellerPricesAndStock() {
        Product__c product = makeProduct('Offer Product', 100, 7, true);
        Partner__c north = new Partner__c(Name='Northside Tech Store', Active__c=true);
        Partner__c value = new Partner__c(Name='ValueHub Electronics', Active__c=true);
        insert new List<Partner__c>{ north, value };
        Partner_Product__c northOffer = new Partner_Product__c(
            Partner__c=north.Id, Product__c=product.Id, Selling_Price__c=90, Available_Stock__c=3, Is_Active__c=true
        );
        Partner_Product__c valueOffer = new Partner_Product__c(
            Partner__c=value.Id, Product__c=product.Id, Selling_Price__c=95, Available_Stock__c=5, Is_Active__c=true
        );
        insert new List<Partner_Product__c>{ northOffer, valueOffer };

        List<OrderCreationController.ProductOfferOption> offers = OrderCreationController.getProductOffers(product.Id);
        System.assertEquals(3, offers.size(), 'The customer can compare store inventory and both seller offers.');
        System.assertEquals(null, offers[0].partnerProductId);
        System.assertEquals('Store inventory', offers[0].sellerName);
        System.assertEquals(100, offers[0].price);
        System.assertEquals(7, offers[0].availableStock);
        System.assertEquals(northOffer.Id, offers[1].partnerProductId);
        System.assertEquals(90, offers[1].price);
        System.assertEquals(3, offers[1].availableStock);
        System.assertEquals(valueOffer.Id, offers[2].partnerProductId);
        System.assertEquals(95, offers[2].price);
        System.assertEquals(5, offers[2].availableStock);

        List<OrderCreationController.ProductCatalogItem> catalog = OrderCreationController.getOrderCatalog();
        OrderCreationController.ProductCatalogItem catalogProduct;
        for (OrderCreationController.ProductCatalogItem item : catalog) {
            if (item.productId == product.Id) catalogProduct = item;
        }
        System.assertNotEquals(null, catalogProduct, 'The active product appears in the Order Entry gallery.');
        System.assertEquals('Offer Product', catalogProduct.name);
        System.assertEquals(3, catalogProduct.offers.size(), 'The gallery includes global inventory and both seller offers.');
    }

    @IsTest static void createOrderPreservesSelectedSellerOffer() {
        Customer__c customer = [SELECT Id FROM Customer__c LIMIT 1];
        Product__c product = makeProduct('Seller Product', 100, 20, true);
        Partner__c partner = new Partner__c(Name='Selected Seller', Active__c=true);
        insert partner;
        Partner_Product__c offer = new Partner_Product__c(
            Partner__c=partner.Id, Product__c=product.Id, Selling_Price__c=85, Available_Stock__c=4, Is_Active__c=true
        );
        insert offer;

        OrderLineInput line = makeLine(product.Id, 2);
        line.partnerProductId = offer.Id;
        Id orderId = OrderCreationController.createOrder(customer.Id, new List<OrderLineInput>{line});

        Order_Item__c createdItem = [
            SELECT Product__c, Partner_Product__c, Partner__c, Partner_Selling_Price__c, Unit_Price__c, Quantity__c
            FROM Order_Item__c WHERE Sales_Order__c=:orderId LIMIT 1
        ];
        System.assertEquals(product.Id, createdItem.Product__c);
        System.assertEquals(offer.Id, createdItem.Partner_Product__c);
        System.assertEquals(partner.Id, createdItem.Partner__c);
        System.assertEquals(85, createdItem.Partner_Selling_Price__c, 'The price is read from the selected Salesforce offer.');
        System.assertEquals(85, createdItem.Unit_Price__c);
        System.assertEquals(2, createdItem.Quantity__c);
    }
}
