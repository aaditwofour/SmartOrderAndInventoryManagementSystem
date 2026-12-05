@IsTest
private class AgentforceProductLookupActionTest {
    @TestSetup
    static void createProducts() {
        Product__c product = new Product__c(
            Name = 'Agentforce Test Keyboard',
            Product_Code__c = 'AF-KEY-001',
            Unit_Price__c = 1250,
            Available_Quantity__c = 8,
            Reorder_Level__c = 2,
            Active__c = true,
            Description__c = 'Mechanical keyboard for lookup testing'
        );
        insert product;
        Partner__c partner = new Partner__c(Name='Agentforce Test Seller', Active__c=true);
        insert partner;
        insert new Partner_Product__c(
            Partner__c=partner.Id, Product__c=product.Id, Selling_Price__c=1199,
            Available_Stock__c=3, Reorder_Level__c=1, Partner_SKU__c='SELLER-KEY-1', Is_Active__c=true
        );
    }

    @IsTest
    static void returnsLiveProductDetails() {
        AgentforceProductLookupAction.Request request =
            new AgentforceProductLookupAction.Request();
        request.searchText = 'AF-KEY-001';

        Test.startTest();
        List<AgentforceProductLookupAction.Response> responses =
            AgentforceProductLookupAction.findProducts(
                new List<AgentforceProductLookupAction.Request>{ request }
            );
        Test.stopTest();

        Assert.areEqual(1, responses.size());
        Assert.isTrue(responses[0].resultText.contains('Agentforce Test Keyboard'));
        Assert.isTrue(responses[0].resultText.contains('1250'));
        Assert.isTrue(responses[0].resultText.contains('8 available'));
        Assert.isTrue(responses[0].resultText.contains('Mechanical keyboard'));
        Assert.isTrue(responses[0].resultText.contains('Seller Agentforce Test Seller: 1199'));
        Assert.isTrue(responses[0].resultText.contains('3 available, SKU SELLER-KEY-1'));
    }

    @IsTest
    static void handlesEmptyAndUnmatchedSearches() {
        List<AgentforceProductLookupAction.Request> requests =
            new List<AgentforceProductLookupAction.Request>();
        AgentforceProductLookupAction.Request emptyRequest =
            new AgentforceProductLookupAction.Request();
        emptyRequest.searchText = ' ';
        requests.add(emptyRequest);

        AgentforceProductLookupAction.Request unmatchedRequest =
            new AgentforceProductLookupAction.Request();
        unmatchedRequest.searchText = 'not-a-product';
        requests.add(unmatchedRequest);

        List<AgentforceProductLookupAction.Response> responses =
            AgentforceProductLookupAction.findProducts(requests);

        Assert.areEqual(2, responses.size());
        Assert.isTrue(responses[0].resultText.contains('Enter a product name'));
        Assert.isTrue(responses[1].resultText.contains('No active products matched'));
        Assert.areEqual(0, AgentforceProductLookupAction.findProducts(null).size());
    }
}
