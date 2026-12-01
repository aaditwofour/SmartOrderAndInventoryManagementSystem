public with sharing class InventoryProcessingService {
    @TestVisible public static Boolean isRestoringInventory = false;

    public static void processApprovedOrders(Set<Id> orderIds) {
        if (orderIds == null || orderIds.isEmpty()) return;

        List<Sales_Order__c> orders = [
            SELECT Id, Order_Status__c, Approval_Status__c, Inventory_Processed__c, Inventory_Source__c
            FROM Sales_Order__c
            WHERE Id IN :orderIds AND Order_Status__c = 'Approved' AND Inventory_Processed__c = false
            FOR UPDATE
        ];
        if (orders.isEmpty()) return;

        Set<Id> eligibleOrderIds = new Map<Id, Sales_Order__c>(orders).keySet();
        Map<Id, Sales_Order__c> ordersById = new Map<Id, Sales_Order__c>(orders);
        List<Order_Item__c> items = [
            SELECT Id, Sales_Order__c, Product__c, Partner_Product__c, Quantity__c
            FROM Order_Item__c WHERE Sales_Order__c IN :eligibleOrderIds
            ORDER BY Sales_Order__c, Partner_Product__c, Product__c, Id
        ];
        Map<Id, Map<Id, Decimal>> quantityByOrderAndProduct = new Map<Id, Map<Id, Decimal>>();
        Map<Id, Map<Id, Decimal>> quantityByOrderAndOffer = new Map<Id, Map<Id, Decimal>>();
        Set<Id> productIds = new Set<Id>();
        Set<Id> offerIds = new Set<Id>();
        Set<Id> invalidLineOrders = new Set<Id>();
        Map<Id, Map<Id, Id>> productByOrderAndOffer = new Map<Id, Map<Id, Id>>();
        for (Order_Item__c item : items) {
            Sales_Order__c parentOrder = ordersById.get(item.Sales_Order__c);
            if (parentOrder.Inventory_Source__c == 'Partner_Product_Offers') {
                if (item.Partner_Product__c == null) {
                    invalidLineOrders.add(item.Sales_Order__c);
                    continue;
                }
                if (!quantityByOrderAndOffer.containsKey(item.Sales_Order__c)) quantityByOrderAndOffer.put(item.Sales_Order__c, new Map<Id, Decimal>());
                Map<Id, Decimal> byOffer = quantityByOrderAndOffer.get(item.Sales_Order__c);
                byOffer.put(item.Partner_Product__c, (byOffer.containsKey(item.Partner_Product__c) ? byOffer.get(item.Partner_Product__c) : 0) + item.Quantity__c);
                if (!productByOrderAndOffer.containsKey(item.Sales_Order__c)) productByOrderAndOffer.put(item.Sales_Order__c, new Map<Id, Id>());
                productByOrderAndOffer.get(item.Sales_Order__c).put(item.Partner_Product__c, item.Product__c);
                offerIds.add(item.Partner_Product__c);
            } else {
                if (item.Partner_Product__c != null) {
                    invalidLineOrders.add(item.Sales_Order__c);
                    continue;
                }
                if (!quantityByOrderAndProduct.containsKey(item.Sales_Order__c)) quantityByOrderAndProduct.put(item.Sales_Order__c, new Map<Id, Decimal>());
                Map<Id, Decimal> byProduct = quantityByOrderAndProduct.get(item.Sales_Order__c);
                byProduct.put(item.Product__c, (byProduct.containsKey(item.Product__c) ? byProduct.get(item.Product__c) : 0) + item.Quantity__c);
                productIds.add(item.Product__c);
            }
        }

        Map<Id, Product__c> products = productIds.isEmpty() ? new Map<Id, Product__c>()
            : new Map<Id, Product__c>([
                SELECT Id, Available_Quantity__c, Active__c
                FROM Product__c WHERE Id IN :productIds FOR UPDATE
            ]);
        Map<Id, Partner_Product__c> offers = offerIds.isEmpty() ? new Map<Id, Partner_Product__c>()
            : new Map<Id, Partner_Product__c>([
                SELECT Id, Product__c, Partner__c, Available_Stock__c, Is_Active__c, Partner__r.Active__c, Product__r.Active__c
                FROM Partner_Product__c WHERE Id IN :offerIds FOR UPDATE
            ]);
        Map<Id, Decimal> remainingProductStock = new Map<Id, Decimal>();
        for (Product__c product : products.values()) remainingProductStock.put(product.Id, product.Available_Quantity__c == null ? 0 : product.Available_Quantity__c);
        Map<Id, Decimal> remainingOfferStock = new Map<Id, Decimal>();
        for (Partner_Product__c offer : offers.values()) remainingOfferStock.put(offer.Id, offer.Available_Stock__c == null ? 0 : offer.Available_Stock__c);
        for (Id orderId : productByOrderAndOffer.keySet()) {
            for (Id offerId : productByOrderAndOffer.get(orderId).keySet()) {
                if (offers.get(offerId) == null || offers.get(offerId).Product__c != productByOrderAndOffer.get(orderId).get(offerId)) invalidLineOrders.add(orderId);
            }
        }

        List<Sales_Order__c> ordersToUpdate = new List<Sales_Order__c>();
        Set<Id> usedProductIds = new Set<Id>();
        Set<Id> usedOfferIds = new Set<Id>();
        for (Sales_Order__c orderRecord : orders) {
            Boolean marketplace = orderRecord.Inventory_Source__c == 'Partner_Product_Offers';
            Map<Id, Decimal> required = marketplace
                ? quantityByOrderAndOffer.get(orderRecord.Id)
                : quantityByOrderAndProduct.get(orderRecord.Id);
            Boolean sufficient = required != null && !required.isEmpty() && !invalidLineOrders.contains(orderRecord.Id);
            if (sufficient && marketplace) {
                for (Id offerId : required.keySet()) {
                    Partner_Product__c offer = offers.get(offerId);
                    if (offer == null || offer.Is_Active__c != true || offer.Partner__r.Active__c != true
                        || offer.Product__r.Active__c != true || remainingOfferStock.get(offerId) < required.get(offerId)) {
                        sufficient = false;
                        break;
                    }
                }
            } else if (sufficient) {
                for (Id productId : required.keySet()) {
                    Product__c product = products.get(productId);
                    if (product == null || product.Active__c != true || remainingProductStock.get(productId) < required.get(productId)) {
                        sufficient = false;
                        break;
                    }
                }
            }

            if (!sufficient) {
                orderRecord.Order_Status__c = 'Rejected';
                orderRecord.Approval_Status__c = 'Rejected';
                ordersToUpdate.add(orderRecord);
                continue;
            }

            for (Id inventoryId : required.keySet()) {
                if (marketplace) {
                    remainingOfferStock.put(inventoryId, remainingOfferStock.get(inventoryId) - required.get(inventoryId));
                    usedOfferIds.add(inventoryId);
                } else {
                    remainingProductStock.put(inventoryId, remainingProductStock.get(inventoryId) - required.get(inventoryId));
                    usedProductIds.add(inventoryId);
                }
            }
            orderRecord.Inventory_Processed__c = true;
            orderRecord.Order_Status__c = 'Processing';
            ordersToUpdate.add(orderRecord);
        }

        List<Product__c> productsToUpdate = new List<Product__c>();
        for (Id productId : usedProductIds) {
            Product__c product = products.get(productId);
            product.Available_Quantity__c = remainingProductStock.get(productId);
            productsToUpdate.add(product);
        }
        List<Partner_Product__c> offersToUpdate = new List<Partner_Product__c>();
        for (Id offerId : usedOfferIds) {
            Partner_Product__c offer = offers.get(offerId);
            offer.Available_Stock__c = remainingOfferStock.get(offerId);
            offersToUpdate.add(offer);
        }
        if (!productsToUpdate.isEmpty()) update productsToUpdate;
        if (!offersToUpdate.isEmpty()) update offersToUpdate;
        if (!ordersToUpdate.isEmpty()) update ordersToUpdate;
    }

    /** Restores stock to the same inventory record deducted when the order was processed. */
    public static void restoreInventoryForCancelledOrders(Set<Id> orderIds) {
        if (orderIds == null || orderIds.isEmpty()) return;
        List<Sales_Order__c> orders = [
            SELECT Id, Order_Status__c, Inventory_Processed__c, Inventory_Source__c
            FROM Sales_Order__c
            WHERE Id IN :orderIds AND Order_Status__c = 'Cancelled' AND Inventory_Processed__c = true
            FOR UPDATE
        ];
        if (orders.isEmpty()) return;

        Map<Id, Sales_Order__c> ordersById = new Map<Id, Sales_Order__c>(orders);
        List<Order_Item__c> items = [
            SELECT Id, Sales_Order__c, Product__c, Partner_Product__c, Quantity__c
            FROM Order_Item__c WHERE Sales_Order__c IN :ordersById.keySet()
            ORDER BY Sales_Order__c, Partner_Product__c, Product__c, Id
        ];
        Map<Id, Decimal> restoreByProduct = new Map<Id, Decimal>();
        Map<Id, Decimal> restoreByOffer = new Map<Id, Decimal>();
        for (Order_Item__c item : items) {
            if (item.Quantity__c == null || item.Quantity__c <= 0) continue;
            Sales_Order__c parentOrder = ordersById.get(item.Sales_Order__c);
            if (parentOrder.Inventory_Source__c == 'Partner_Product_Offers') {
                if (item.Partner_Product__c == null) continue;
                restoreByOffer.put(item.Partner_Product__c, (restoreByOffer.containsKey(item.Partner_Product__c) ? restoreByOffer.get(item.Partner_Product__c) : 0) + item.Quantity__c);
            } else {
                if (item.Partner_Product__c != null || item.Product__c == null) continue;
                restoreByProduct.put(item.Product__c, (restoreByProduct.containsKey(item.Product__c) ? restoreByProduct.get(item.Product__c) : 0) + item.Quantity__c);
            }
        }

        if (!restoreByProduct.isEmpty()) {
            List<Product__c> products = [SELECT Id, Available_Quantity__c FROM Product__c WHERE Id IN :restoreByProduct.keySet() FOR UPDATE];
            for (Product__c product : products) product.Available_Quantity__c = (product.Available_Quantity__c == null ? 0 : product.Available_Quantity__c) + restoreByProduct.get(product.Id);
            if (!products.isEmpty()) update products;
        }
        if (!restoreByOffer.isEmpty()) {
            List<Partner_Product__c> offers = [SELECT Id, Available_Stock__c FROM Partner_Product__c WHERE Id IN :restoreByOffer.keySet() FOR UPDATE];
            for (Partner_Product__c offer : offers) offer.Available_Stock__c = (offer.Available_Stock__c == null ? 0 : offer.Available_Stock__c) + restoreByOffer.get(offer.Id);
            if (!offers.isEmpty()) update offers;
        }

        for (Sales_Order__c orderRecord : orders) orderRecord.Inventory_Processed__c = false;
        isRestoringInventory = true;
        try {
            update orders;
        } finally {
            isRestoringInventory = false;
        }
    }
}
