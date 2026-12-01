@IsTest
private class StorefrontAnalyticsApiTest {
    private static String hexKey(String seedChar) {
        return seedChar.repeat(64);
    }

    private static void setupRequest(String bodyJson) {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/website/analytics/visit';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(bodyJson);
        RestContext.request = request;
        RestContext.response = new RestResponse();
    }

    @IsTest
    static void recordsVisitorSessionIdempotentPageViewAndRepeatVisit() {
        String visitorKey = hexKey('a');
        String session1 = hexKey('b');
        String view1 = hexKey('1');

        Test.startTest();
        setupRequest(JSON.serialize(new Map<String, Object>{
            'visitorKey' => visitorKey,
            'sessionKey' => session1,
            'pageViewKey' => view1,
            'path' => '/#catalog'
        }));
        StorefrontAnalyticsApi.recordPageView();
        Map<String, Object> firstResponse = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );

        // Duplicate pageViewKey must be idempotent.
        setupRequest(JSON.serialize(new Map<String, Object>{
            'visitorKey' => visitorKey,
            'sessionKey' => session1,
            'pageViewKey' => view1,
            'path' => '/#catalog'
        }));
        StorefrontAnalyticsApi.recordPageView();
        Map<String, Object> duplicateResponse = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        System.assertEquals(1, Integer.valueOf(firstResponse.get('sessions')));
        System.assertEquals(1, Integer.valueOf(firstResponse.get('pageViews')));
        System.assertEquals(false, Boolean.valueOf(firstResponse.get('repeatVisitor')));

        System.assertEquals(1, Integer.valueOf(duplicateResponse.get('sessions')));
        System.assertEquals(1, Integer.valueOf(duplicateResponse.get('pageViews')));
    }

    @IsTest
    static void recordsNewSessionAndRepeatVisit() {
        String visitorKey = hexKey('a');
        String session2 = hexKey('c');
        String view2 = hexKey('2');
        String view3 = hexKey('3');

        // Insert a visitor and a page view from a previous session to ensure repeat visitor logic
        Storefront_Visitor__c visitor = new Storefront_Visitor__c(
            Visitor_Key__c = visitorKey,
            Last_Session_Key__c = hexKey('b'),
            Total_Sessions__c = 1,
            Total_Page_Views__c = 1
        );
        insert visitor;
        Storefront_Page_View__c pv = new Storefront_Page_View__c(
            Visitor__c = visitor.Id,
            Page_View_Key__c = view2,
            Page_Path__c = '/#shoppingBag',
            Viewed_At__c = System.now()
        );
        insert pv;

        Test.startTest();
        setupRequest(JSON.serialize(new Map<String, Object>{
            'visitorKey' => visitorKey,
            'sessionKey' => session2,
            'pageViewKey' => view3, // Use a NEW pageViewKey to test new session + page view
            'path' => '/#shoppingBag'
        }));
        StorefrontAnalyticsApi.recordPageView();
        Map<String, Object> repeatResponse = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        Test.stopTest();

        System.assertEquals(2, Integer.valueOf(repeatResponse.get('sessions')));
        System.assertEquals(2, Integer.valueOf(repeatResponse.get('pageViews')));
        System.assertEquals(true, Boolean.valueOf(repeatResponse.get('repeatVisitor')));
        System.assertEquals(2, [SELECT COUNT() FROM Storefront_Page_View__c]);
    }

    @IsTest
    static void rejectsInvalidKeysAndPaths() {
        Test.startTest();
        setupRequest(JSON.serialize(new Map<String, Object>{
            'visitorKey' => 'too-short',
            'sessionKey' => hexKey('b'),
            'pageViewKey' => hexKey('1'),
            'path' => '/'
        }));
        StorefrontAnalyticsApi.recordPageView();
        System.assertEquals(400, RestContext.response.statusCode);

        setupRequest(JSON.serialize(new Map<String, Object>{
            'visitorKey' => hexKey('a'),
            'sessionKey' => hexKey('b'),
            'pageViewKey' => hexKey('1'),
            'path' => 'https://evil.example/redirect'
        }));
        StorefrontAnalyticsApi.recordPageView();
        System.assertEquals(400, RestContext.response.statusCode);
        Test.stopTest();
    }
}
