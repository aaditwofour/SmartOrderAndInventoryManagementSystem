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
}