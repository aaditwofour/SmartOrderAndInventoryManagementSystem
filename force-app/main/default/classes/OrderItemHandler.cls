public with sharing class OrderItemHandler {
    public static void beforeSave(List<Order_Item__c> records, Map<Id, Order_Item__c> oldMap) {
        Set<Id> orderIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        Set<Id> offerIds = new Set<Id>();
        for (Order_Item__c item : records) {
            if (item.Sales_Order__c != null) orderIds.add(item.Sales_Order__c);
            if (item.Product__c != null) productIds.add(item.Product__c);
            if (item.Partner_Product__c != null) offerIds.add(item.Partner_Product__c);
            if (item.Quantity__c == null || item.Quantity__c <= 0 || item.Quantity__c != item.Quantity__c.setScale(0)) {
                item.addError('Quantity must be a whole number greater than zero.');
            }
        }

        Map<Id, Sales_Order__c> orders = new Map<Id, Sales_Order__c>([
            SELECT Id, Order_Status__c, Discount_Percent__c, Inventory_Source__c
            FROM Sales_Order__c WHERE Id IN :orderIds
        ]);
        Map<Id, Product__c> products = new Map<Id, Product__c>([
            SELECT Id, Unit_Price__c, Active__c FROM Product__c WHERE Id IN :productIds
        ]);
        Map<Id, Partner_Product__c> offers = offerIds.isEmpty() ? new Map<Id, Partner_Product__c>()
            : new Map<Id, Partner_Product__c>([
                SELECT Id, Partner__c, Product__c, Selling_Price__c, Is_Active__c,
                    Partner__r.Active__c, Product__r.Active__c
                FROM Partner_Product__c WHERE Id IN :offerIds
            ]);

        for (Order_Item__c item : records) {
            Sales_Order__c parentOrder = orders.get(item.Sales_Order__c);
            Product__c product = products.get(item.Product__c);
            if (parentOrder == null || parentOrder.Order_Status__c != 'Draft') {
                item.addError('Order items can only be added or changed while the order is Draft.');
            }
            if (product == null || parentOrder == null) {
                item.addError('Select a product.');
                continue;
            }
            if (product.Active__c != true) item.addError('Inactive products cannot be ordered.');

            Boolean partnerMarketplace = parentOrder.Inventory_Source__c == 'Partner_Product_Offers';
            if (partnerMarketplace && item.Partner_Product__c == null) {
                item.addError('Select a partner offer for every marketplace order line.');
                continue;
            }
            if (!partnerMarketplace && item.Partner_Product__c != null) {
                item.addError('Partner offers can only be used on Partner Product Offers orders.');
                continue;
            }

            Boolean offerChanged = oldMap == null || !oldMap.containsKey(item.Id)
                || oldMap.get(item.Id).Partner_Product__c != item.Partner_Product__c;
            Boolean productChanged = oldMap != null && oldMap.containsKey(item.Id)
                && oldMap.get(item.Id).Product__c != item.Product__c;
            Decimal authoritativePrice;
            if (partnerMarketplace) {
                Partner_Product__c offer = offers.get(item.Partner_Product__c);
                if (offer == null || offer.Product__c != item.Product__c) {
                    item.addError('The selected partner offer does not match this product.');
                    continue;
                }
                if (offer.Is_Active__c != true || offer.Partner__r.Active__c != true || offer.Product__r.Active__c != true) {
                    item.addError('The selected partner offer is no longer available.');
                }
                if (offer.Selling_Price__c == null || offer.Selling_Price__c <= 0) {
                    item.addError('The selected partner offer has an invalid selling price.');
                    continue;
                }
                if (item.Partner__c != null && item.Partner__c != offer.Partner__c) {
                    item.addError('The selected partner does not match the partner offer.');
                    continue;
                }
                item.Partner__c = offer.Partner__c;
                authoritativePrice = offer.Selling_Price__c;
                if (offerChanged || oldMap == null || !oldMap.containsKey(item.Id)) {
                    item.Partner_Selling_Price__c = authoritativePrice;
                    item.Unit_Price__c = authoritativePrice;
                } else {
                    item.Partner_Selling_Price__c = oldMap.get(item.Id).Partner_Selling_Price__c;
                    item.Unit_Price__c = oldMap.get(item.Id).Unit_Price__c;
                }
            } else {
                authoritativePrice = product.Unit_Price__c;
            }

            if (!partnerMarketplace && (item.Unit_Price__c == null || productChanged)) {
                item.Unit_Price__c = authoritativePrice;
            }
            if (item.Unit_Price__c == null || item.Unit_Price__c < 0) {
                item.addError('A valid unit price is required.');
                continue;
            }
            Decimal discount = parentOrder.Discount_Percent__c == null ? 0 : parentOrder.Discount_Percent__c;
            item.Discounted_Line_Total__c = (item.Quantity__c * item.Unit_Price__c * (1 - discount / 100)).setScale(2);
        }
    }
}
