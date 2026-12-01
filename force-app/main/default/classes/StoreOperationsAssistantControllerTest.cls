@IsTest
private class StoreOperationsAssistantControllerTest {
    @TestSetup static void setupData() {
        Product__c product = new Product__c(
            Name='Test Laptop', Product_Code__c='LAP-001',
            Unit_Price__c=55000, Available_Quantity__c=17, Reorder_Level__c=5, Active__c=true
        );
        insert product;
    }

    @IsTest static void lookupProductsReturnsStock() {
        Test.startTest();
        String result = StoreOperationsAssistantController.lookupProducts('LAP-001');
        Test.stopTest();

        System.assert(result.contains('Test Laptop'), 'Result should contain product name');
        System.assert(result.contains('55000'), 'Result should contain price');
        System.assert(result.contains('17 available'), 'Result should contain stock');
    }

    @IsTest static void lookupProductsHandlesNoMatch() {
        Test.startTest();
        String result = StoreOperationsAssistantController.lookupProducts('NONEXISTENT-CODE');
        Test.stopTest();

        System.assert(result.contains('No active products matched'), 'Should return no-match message');
    }

    @IsTest static void lookupProductsHandlesBlankSearch() {
        Test.startTest();
        String result = StoreOperationsAssistantController.lookupProducts('');
        Test.stopTest();

        System.assert(result.contains('Enter a product name'), 'Should ask for search term');
    }

    @IsTest static void lookupProductsHandlesNullSearch() {
        Test.startTest();
        String result = StoreOperationsAssistantController.lookupProducts(null);
        Test.stopTest();

        System.assert(result.contains('Enter a product name'), 'Should ask for search term');
    }
}