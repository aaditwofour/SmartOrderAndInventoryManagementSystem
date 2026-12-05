public with sharing class AgentforceProductLookupAction {
    public class Request {
        @InvocableVariable(required=true label='Product Search' description='Product name or product code to search for.')
        public String searchText;
    }

    public class Response {
        @InvocableVariable(label='Product Results' description='Matching active products with global inventory and current partner offer prices and stock from Salesforce.')
        public String resultText;
    }

    @InvocableMethod(label='Find Store Products' description='Search active store products and return global inventory plus active partner offer prices and stock. Read-only.')
    public static List<Response> findProducts(List<Request> requests) {
        List<Response> responses = new List<Response>();
        if (requests == null) return responses;

        for (Request request : requests) {
            Response response = new Response();
            response.resultText = lookup(request == null ? null : request.searchText);
            responses.add(response);
        }
        return responses;
    }

    private static String lookup(String searchText) {
        if (String.isBlank(searchText)) return 'Enter a product name or product code.';
        String searchPattern = '%' + searchText.trim() + '%';
        List<Product__c> products = [
            SELECT Id, Name, Product_Code__c, Unit_Price__c, Available_Quantity__c, Description__c
            FROM Product__c
            WHERE Active__c = true AND (Name LIKE :searchPattern OR Product_Code__c LIKE :searchPattern)
            WITH USER_MODE
            ORDER BY Name
            LIMIT 10
        ];
        if (products.isEmpty()) return 'No active products matched that search.';

        Set<Id> productIds = new Map<Id, Product__c>(products).keySet();
        Map<Id, List<Partner_Product__c>> offersByProduct = new Map<Id, List<Partner_Product__c>>();
        for (Partner_Product__c offer : [
            SELECT Product__c, Partner__r.Name, Selling_Price__c, Available_Stock__c, Partner_SKU__c
            FROM Partner_Product__c
            WHERE Product__c IN :productIds AND Is_Active__c = true AND Available_Stock__c > 0
                AND Selling_Price__c > 0 AND Partner__r.Active__c = true
            WITH USER_MODE
            ORDER BY Selling_Price__c, Partner__r.Name
        ]) {
            if (!offersByProduct.containsKey(offer.Product__c)) offersByProduct.put(offer.Product__c, new List<Partner_Product__c>());
            offersByProduct.get(offer.Product__c).add(offer);
        }

        List<String> summaries = new List<String>();
        for (Product__c product : products) {
            String summary = product.Name + ' (' + product.Product_Code__c + '): global inventory price '
                + String.valueOf(product.Unit_Price__c) + '; '
                + String.valueOf(product.Available_Quantity__c) + ' available.';
            List<Partner_Product__c> productOffers = offersByProduct.get(product.Id);
            if (productOffers != null) {
                for (Partner_Product__c offer : productOffers) {
                    summary += ' Seller ' + offer.Partner__r.Name + ': ' + String.valueOf(offer.Selling_Price__c)
                        + ', ' + String.valueOf(offer.Available_Stock__c) + ' available'
                        + (String.isBlank(offer.Partner_SKU__c) ? '' : ', SKU ' + offer.Partner_SKU__c) + '.';
                }
            }
            if (String.isNotBlank(product.Description__c)) summary += ' ' + product.Description__c;
            summaries.add(summary);
        }
        return String.join(summaries, '\n');
    }
}
