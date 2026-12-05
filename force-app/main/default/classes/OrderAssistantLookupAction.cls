public with sharing class OrderAssistantLookupAction {
    public class Request {
        @InvocableVariable(required=true label='Lookup Type' description='CHECK_STOCK, PENDING_APPROVALS, ORDER_DETAILS, or INVOICE_STATUS')
        public String lookupType;
        @InvocableVariable(label='Product, Order, or Invoice Search Value')
        public String lookupValue;
        @InvocableVariable(label='Verified Customer Email' description='Optional email used to restrict customer order tracking.')
        public String customerEmail;
    }

    public class Response {
        @InvocableVariable(label='Lookup Result')
        public String resultText;
    }

    @InvocableMethod(label='Look Up Order and Inventory Information' description='Read-only inventory, order, approval, and invoice lookups for authorized users.')
    public static List<Response> execute(List<Request> requests) {
        List<Response> responses = new List<Response>();
        if (requests == null) return responses;

        for (Request request : requests) {
            Response response = new Response();
            response.resultText = handleRequest(request);
            responses.add(response);
        }
        return responses;
    }

    private static String handleRequest(Request request) {
        if (request == null || String.isBlank(request.lookupType)) {
            return 'Choose a lookup type: CHECK_STOCK, PENDING_APPROVALS, ORDER_DETAILS, or INVOICE_STATUS.';
        }

        String typeName = request.lookupType.trim().toUpperCase();
        try {
            if (typeName == 'CHECK_STOCK') return lookupStock(request.lookupValue);
            if (typeName == 'PENDING_APPROVALS') return lookupPendingApprovals();
            if (typeName == 'ORDER_DETAILS') return lookupOrder(request.lookupValue, request.customerEmail);
            if (typeName == 'INVOICE_STATUS') return lookupInvoice(request.lookupValue);
            return 'Unsupported lookup type. Choose CHECK_STOCK, PENDING_APPROVALS, ORDER_DETAILS, or INVOICE_STATUS.';
        } catch (Exception e) {
            return 'The lookup could not be completed. Check record access and try again.';
        }
    }

    private static String lookupStock(String searchValue) {
        if (String.isBlank(searchValue)) return 'Enter a product name or product code.';
        List<String> searchTerms = new List<String>{ searchValue.trim() };
        for (String token : searchValue.trim().split('[^a-zA-Z0-9]+')) {
            if (String.isBlank(token)) continue;

            Boolean numericOnly = true;
            for (Integer index = 0; index < token.length(); index++) {
                if (!'0123456789'.contains(token.substring(index, index + 1))) {
                    numericOnly = false;
                    break;
                }
            }
            if (!numericOnly) searchTerms.add(token);
        }
        if (searchTerms.isEmpty()) return 'Enter a product name or product code.';

        Map<String, Object> bindValues = new Map<String, Object>();
        List<String> matchingTerms = new List<String>();
        Integer termNumber = 0;
        for (String term : searchTerms) {
            String bindName = 'searchTerm' + termNumber++;
            bindValues.put(bindName, '%' + term + '%');
            matchingTerms.add('Name LIKE :' + bindName);
            matchingTerms.add('Product_Code__c LIKE :' + bindName);
        }
        String queryString = 'SELECT Id, Name, Product_Code__c, Unit_Price__c, Available_Quantity__c, Reorder_Level__c, Description__c '
            + 'FROM Product__c WHERE Active__c = true AND (' + String.join(matchingTerms, ' OR ') + ') '
            + 'ORDER BY Name LIMIT 10';
        List<Product__c> products = (List<Product__c>) Database.queryWithBinds(
            queryString, bindValues, AccessLevel.USER_MODE
        );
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
            String descText = String.isNotBlank(product.Description__c) ? ' Description: ' + product.Description__c + '.' : '';
            String summary = product.Name + ' (' + product.Product_Code__c + '): Global inventory price: '
                + String.valueOf(product.Unit_Price__c) + '; '
                + String.valueOf(product.Available_Quantity__c) + ' available; reorder at '
                + String.valueOf(product.Reorder_Level__c) + '.' + descText;
            List<Partner_Product__c> offers = offersByProduct.get(product.Id);
            if (offers != null) {
                for (Partner_Product__c offer : offers) {
                    summary += ' Partner offer from ' + offer.Partner__r.Name + ': '
                        + String.valueOf(offer.Selling_Price__c) + ', '
                        + String.valueOf(offer.Available_Stock__c) + ' available'
                        + (String.isBlank(offer.Partner_SKU__c) ? '' : ', SKU ' + offer.Partner_SKU__c) + '.';
                }
            }
            summaries.add(summary);
        }
        return String.join(summaries, '\n');
    }

    private static String lookupPendingApprovals() {
        List<Partner__c> partners = [
            SELECT Name, Discount_Code__c, Discount_Percent__c
            FROM Partner__c
            WHERE Approval_Status__c = 'Pending'
            WITH USER_MODE
            ORDER BY CreatedDate ASC
            LIMIT 20
        ];
        if (partners.isEmpty()) return 'There are no pending partner discount approvals visible to you.';

        List<String> summaries = new List<String>();
        for (Partner__c partner : partners) {
            summaries.add(partner.Name + ' discount code ' + partner.Discount_Code__c + ' at '
                + String.valueOf(partner.Discount_Percent__c) + '% is awaiting approval.');
        }
        return String.join(summaries, '\n');
    }

    private static String lookupOrder(String lookupValue, String customerEmail) {
        if (String.isBlank(lookupValue)) return 'Enter a Salesforce order number or record ID.';
        String key = lookupValue.trim();
        String verifiedEmail = String.isBlank(customerEmail) ? null : customerEmail.trim().toLowerCase();
        String queryString = 'SELECT Name, Customer__r.Name, Customer__r.Email__c, Order_Date__c, Order_Status__c, '
            + 'Approval_Status__c, Order_Total__c, Sync_Status__c FROM Sales_Order__c WHERE ';
        Map<String, Object> bindValues = new Map<String, Object>();
        if (key.length() == 15 || key.length() == 18) {
            bindValues.put('orderId', Id.valueOf(key));
            queryString += 'Id = :orderId';
        } else {
            bindValues.put('key', key);
            queryString += 'Name = :key';
        }
        if (verifiedEmail != null) {
            bindValues.put('verifiedEmail', verifiedEmail);
            queryString += ' AND Customer__r.Email__c = :verifiedEmail';
        }
        queryString += ' LIMIT 1';
        List<Sales_Order__c> orders = (List<Sales_Order__c>) Database.queryWithBinds(
            queryString, bindValues, AccessLevel.USER_MODE
        );
        if (orders.isEmpty()) return 'No matching order was found or the order is not visible to you.';

        Sales_Order__c orderRecord = orders[0];
        String customerName = orderRecord.Customer__r == null ? 'No customer' : orderRecord.Customer__r.Name;
        return orderRecord.Name + ': ' + orderRecord.Order_Status__c + ', approval '
            + orderRecord.Approval_Status__c + ', customer ' + customerName + ', total '
            + String.valueOf(orderRecord.Order_Total__c) + ', sync ' + orderRecord.Sync_Status__c + '.';
    }

    private static String lookupInvoice(String lookupValue) {
        if (String.isBlank(lookupValue)) return 'Enter an invoice number or external invoice ID.';
        String key = lookupValue.trim();
        List<Invoice__c> invoices = [
            SELECT Name, External_Invoice_ID__c, Sync_Status__c, Invoice_Amount__c, Invoice_Date__c
            FROM Invoice__c
            WHERE Name=:key OR External_Invoice_ID__c=:key
            WITH USER_MODE
            ORDER BY Invoice_Date__c DESC
            LIMIT 1
        ];
        if (invoices.isEmpty()) return 'No matching invoice was found or the invoice is not visible to you.';

        Invoice__c invoiceRecord = invoices[0];
        return invoiceRecord.Name + ': sync ' + invoiceRecord.Sync_Status__c + ', external ID '
            + invoiceRecord.External_Invoice_ID__c + ', amount '
            + String.valueOf(invoiceRecord.Invoice_Amount__c) + ', dated '
            + String.valueOf(invoiceRecord.Invoice_Date__c) + '.';
    }
}
