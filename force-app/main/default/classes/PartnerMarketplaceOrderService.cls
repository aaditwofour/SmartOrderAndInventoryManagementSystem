public with sharing class PartnerMarketplaceOrderService {
    public class MarketplaceException extends Exception {}

    public class LineInput {
        public Id productId;
        public Id partnerProductId;
        public Decimal quantity;
    }

    public static Id createOrder(Id customerId, String requestKey, List<LineInput> lines, String discountCode) {
        requireCreateAccess();
        if (customerId == null) throw new MarketplaceException('Select a customer.');
        if (String.isBlank(requestKey) || requestKey.length() > 100) throw new MarketplaceException('A valid checkout request ID is required.');
        if (lines == null || lines.isEmpty() || lines.size() > 50) throw new MarketplaceException('Add between 1 and 50 order lines.');

        Boolean hasGlobalLines = false;
        Boolean hasPartnerLines = false;
        for (LineInput line : lines) {
            if (line != null && line.partnerProductId == null) hasGlobalLines = true;
            else hasPartnerLines = true;
        }
        if (hasGlobalLines && hasPartnerLines) throw new MarketplaceException('Products from store inventory and partner sellers must be checked out separately.');
        if (hasGlobalLines) return createGlobalInventoryOrder(customerId, requestKey, lines, discountCode);

        List<Sales_Order__c> priorOrders = [
            SELECT Id, Inventory_Source__c FROM Sales_Order__c
            WHERE Website_Order_ID__c = :requestKey WITH USER_MODE LIMIT 1 FOR UPDATE
        ];
        if (!priorOrders.isEmpty()) {
            if (priorOrders[0].Inventory_Source__c != 'Partner_Product_Offers') {
                throw new MarketplaceException('This checkout request ID is already in use. Refresh the page and try again.');
            }
            return priorOrders[0].Id;
        }

        Map<Id, Decimal> quantityByOffer = new Map<Id, Decimal>();
        Map<Id, Id> productByOffer = new Map<Id, Id>();
        Set<Id> offerIds = new Set<Id>();
        for (LineInput line : lines) {
            if (line == null || line.productId == null || line.partnerProductId == null
                || line.quantity == null || line.quantity <= 0 || line.quantity != line.quantity.setScale(0)) {
                throw new MarketplaceException('Each order line needs a product, a seller offer, and a whole-number quantity greater than zero.');
            }
            if (productByOffer.containsKey(line.partnerProductId) && productByOffer.get(line.partnerProductId) != line.productId) {
                throw new MarketplaceException('The selected offer was paired with more than one product.');
            }
            productByOffer.put(line.partnerProductId, line.productId);
            quantityByOffer.put(line.partnerProductId, (quantityByOffer.containsKey(line.partnerProductId) ? quantityByOffer.get(line.partnerProductId) : 0) + line.quantity);
            offerIds.add(line.partnerProductId);
        }

        Customer__c customer;
        try {
            customer = [SELECT Id, Portal_Contact__c FROM Customer__c WHERE Id = :customerId WITH USER_MODE LIMIT 1];
        } catch (Exception e) {
            throw new MarketplaceException('The selected customer is unavailable.');
        }
        List<Partner_Product__c> lockedOffers = [
            SELECT Id, Partner__c, Partner__r.Name, Partner__r.Active__c, Partner__r.Discount_Code__c,
                Partner__r.Discount_Percent__c, Partner__r.Approval_Status__c,
                Product__c, Product__r.Name, Product__r.Active__c,
                Selling_Price__c, Available_Stock__c, Is_Active__c
            FROM Partner_Product__c
            WHERE Id IN :offerIds WITH USER_MODE
            FOR UPDATE
        ];
        Map<Id, Partner_Product__c> offersById = new Map<Id, Partner_Product__c>(lockedOffers);
        if (offersById.size() != offerIds.size()) throw new MarketplaceException('One of the selected seller offers is unavailable.');

        Id singlePartnerId;
        Set<String> sellerNames = new Set<String>();
        for (Id offerId : quantityByOffer.keySet()) {
            Partner_Product__c offer = offersById.get(offerId);
            if (offer.Product__c != productByOffer.get(offerId) || offer.Is_Active__c != true
                || offer.Partner__r.Active__c != true || offer.Product__r.Active__c != true) {
                throw new MarketplaceException('One of the selected seller offers is no longer available.');
            }
            if (offer.Selling_Price__c == null || offer.Selling_Price__c <= 0) {
                throw new MarketplaceException('One of the selected seller offers has an invalid price.');
            }
            if (offer.Available_Stock__c == null || offer.Available_Stock__c < quantityByOffer.get(offerId)) {
                throw new MarketplaceException('There is not enough stock for ' + offer.Product__r.Name + ' from ' + offer.Partner__r.Name + '.');
            }
            sellerNames.add(offer.Partner__r.Name);
            if (singlePartnerId == null) singlePartnerId = offer.Partner__c;
            else if (singlePartnerId != offer.Partner__c && String.isNotBlank(discountCode)) {
                throw new MarketplaceException('A partner discount code can only be applied to products sold by that partner.');
            }
        }

        Partner__c discountPartner;
        String normalizedCode = String.isBlank(discountCode) ? null : discountCode.trim().toUpperCase();
        Decimal discountPercent = 0;
        if (normalizedCode != null) {
            List<Partner__c> codeMatches = [
                SELECT Id, Name, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Active__c
                FROM Partner__c WHERE Discount_Code__c = :normalizedCode WITH USER_MODE LIMIT 2
            ];
            if (codeMatches.size() != 1) throw new MarketplaceException('That partner discount code is invalid.');
            discountPartner = codeMatches[0];
            if (discountPartner.Active__c != true || discountPartner.Id != singlePartnerId) {
                throw new MarketplaceException('That discount code does not belong to the selected seller.');
            }
            if (discountPartner.Approval_Status__c == 'Pending') throw new MarketplaceException('That partner discount code is awaiting approval.');
            if (discountPartner.Approval_Status__c == 'Rejected') throw new MarketplaceException('That partner discount code was not approved.');
            if (discountPartner.Discount_Percent__c > 40 && discountPartner.Approval_Status__c != 'Approved') {
                throw new MarketplaceException('That partner discount code is awaiting approval.');
            }
            if (discountPartner.Approval_Status__c != 'Approved' && discountPartner.Approval_Status__c != 'Not Required') {
                throw new MarketplaceException('That partner discount code is not available.');
            }
            discountPercent = discountPartner.Discount_Percent__c == null ? 0 : discountPartner.Discount_Percent__c;
        }

        List<String> sortedSellerNames = new List<String>();
        sortedSellerNames.addAll(sellerNames);
        sortedSellerNames.sort();

        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id,
            Portal_Contact__c=customer.Portal_Contact__c,
            Website_Order_ID__c=requestKey,
            Order_Date__c=Date.today(),
            Order_Status__c='Draft',
            Inventory_Source__c='Partner_Product_Offers',
            Partner__c=discountPartner == null ? null : discountPartner.Id,
            Partner_Sellers__c=String.join(sortedSellerNames, '; '),
            Discount_Code__c=normalizedCode,
            Discount_Percent__c=discountPercent
        );
        insert as user orderRecord;

        List<Order_Item__c> orderItems = new List<Order_Item__c>();
        Integer lineNumber = 0;
        for (LineInput line : lines) {
            Partner_Product__c offer = offersById.get(line.partnerProductId);
            lineNumber++;
            orderItems.add(new Order_Item__c(
                Sales_Order__c=orderRecord.Id,
                Product__c=line.productId,
                Partner_Product__c=offer.Id,
                Partner__c=offer.Partner__c,
                Partner_Selling_Price__c=offer.Selling_Price__c,
                Unit_Price__c=offer.Selling_Price__c,
                Quantity__c=line.quantity,
                Website_Order_Item_ID__c=requestKey + '-' + String.valueOf(lineNumber)
            ));
        }
        insert as user orderItems;

        orderRecord.Order_Status__c='Submitted';
        update as user orderRecord;
        return orderRecord.Id;
    }

    private static Id createGlobalInventoryOrder(Id customerId, String requestKey, List<LineInput> lines, String discountCode) {
        if (!Schema.sObjectType.Product__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Unit_Price__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Available_Quantity__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Active__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Partner__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.fields.Website_Order_ID__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Website_Order_Item_ID__c.isCreateable()) {
            throw new MarketplaceException('The connected Salesforce user does not have permission to create store inventory orders.');
        }
        List<Sales_Order__c> priorOrders = [
            SELECT Id, Inventory_Source__c FROM Sales_Order__c
            WHERE Website_Order_ID__c = :requestKey WITH USER_MODE LIMIT 1 FOR UPDATE
        ];
        if (!priorOrders.isEmpty()) {
            if (priorOrders[0].Inventory_Source__c != 'Global_Product_Inventory') {
                throw new MarketplaceException('This checkout request ID is already in use. Refresh the page and try again.');
            }
            return priorOrders[0].Id;
        }

        Map<Id, Decimal> quantityByProduct = new Map<Id, Decimal>();
        for (LineInput line : lines) {
            if (line == null || line.productId == null || line.partnerProductId != null
                || line.quantity == null || line.quantity <= 0 || line.quantity != line.quantity.setScale(0)) {
                throw new MarketplaceException('Each store inventory line needs a product and a whole-number quantity greater than zero.');
            }
            quantityByProduct.put(line.productId, (quantityByProduct.containsKey(line.productId) ? quantityByProduct.get(line.productId) : 0) + line.quantity);
        }
        Customer__c customer;
        try {
            customer = [SELECT Id FROM Customer__c WHERE Id = :customerId WITH USER_MODE LIMIT 1];
        } catch (Exception e) {
            throw new MarketplaceException('The selected customer is unavailable.');
        }
        Set<Id> globalProductIds = quantityByProduct.keySet();
        List<Product__c> lockedProducts = [
            SELECT Id, Name, Unit_Price__c, Available_Quantity__c, Active__c, Partner__c
            FROM Product__c WHERE Id IN :globalProductIds WITH USER_MODE FOR UPDATE
        ];
        Map<Id, Product__c> productsById = new Map<Id, Product__c>(lockedProducts);
        if (productsById.size() != quantityByProduct.size()) throw new MarketplaceException('One of the selected store products is unavailable.');
        Set<Id> productPartnerIds = new Set<Id>();
        for (Id productId : quantityByProduct.keySet()) {
            Product__c product = productsById.get(productId);
            if (product.Active__c != true) throw new MarketplaceException(product.Name + ' is inactive.');
            if (product.Unit_Price__c == null || product.Unit_Price__c <= 0) throw new MarketplaceException(product.Name + ' has an invalid price.');
            if (product.Available_Quantity__c == null || product.Available_Quantity__c < quantityByProduct.get(productId)) {
                throw new MarketplaceException('There is not enough store inventory for ' + product.Name + '.');
            }
            if (product.Partner__c != null) productPartnerIds.add(product.Partner__c);
        }

        Partner__c discountPartner;
        String normalizedCode = String.isBlank(discountCode) ? null : discountCode.trim().toUpperCase();
        Decimal discountPercent = 0;
        if (normalizedCode != null) {
            List<Partner__c> codeMatches = [
                SELECT Id, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Active__c
                FROM Partner__c WHERE Discount_Code__c = :normalizedCode WITH USER_MODE LIMIT 2
            ];
            if (codeMatches.size() != 1) throw new MarketplaceException('That partner discount code is invalid.');
            discountPartner = codeMatches[0];
            if (discountPartner.Active__c != true || (productPartnerIds.size() > 0 && (productPartnerIds.size() != 1 || !productPartnerIds.contains(discountPartner.Id)))) {
                throw new MarketplaceException('That discount code does not apply to the selected store inventory.');
            }
            if (discountPartner.Approval_Status__c == 'Pending') throw new MarketplaceException('That partner discount code is awaiting approval.');
            if (discountPartner.Approval_Status__c == 'Rejected') throw new MarketplaceException('That partner discount code was not approved.');
            if (discountPartner.Discount_Percent__c > 40 && discountPartner.Approval_Status__c != 'Approved') {
                throw new MarketplaceException('That partner discount code is awaiting approval.');
            }
            if (discountPartner.Approval_Status__c != 'Approved' && discountPartner.Approval_Status__c != 'Not Required') {
                throw new MarketplaceException('That partner discount code is not available.');
            }
            discountPercent = discountPartner.Discount_Percent__c == null ? 0 : discountPartner.Discount_Percent__c;
        }

        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id,
            Website_Order_ID__c=requestKey,
            Order_Date__c=Date.today(),
            Order_Status__c='Draft',
            Inventory_Source__c='Global_Product_Inventory',
            Partner__c=discountPartner == null ? null : discountPartner.Id,
            Discount_Code__c=normalizedCode,
            Discount_Percent__c=discountPercent
        );
        insert as user orderRecord;
        List<Order_Item__c> orderItems = new List<Order_Item__c>();
        Integer lineNumber = 0;
        for (LineInput line : lines) {
            lineNumber++;
            orderItems.add(new Order_Item__c(
                Sales_Order__c=orderRecord.Id,
                Product__c=line.productId,
                Quantity__c=line.quantity,
                Website_Order_Item_ID__c=requestKey + '-' + String.valueOf(lineNumber)
            ));
        }
        insert as user orderItems;
        orderRecord.Order_Status__c='Submitted';
        update as user orderRecord;
        return orderRecord.Id;
    }

    private static void requireCreateAccess() {
        if (!Schema.sObjectType.Customer__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Partner__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Selling_Price__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Available_Stock__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Is_Active__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Customer__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Portal_Contact__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Date__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Status__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Inventory_Source__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Website_Order_ID__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Sales_Order__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Product__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Quantity__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Partner_Product__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Partner__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Partner_Selling_Price__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Unit_Price__c.isCreateable()) {
            throw new MarketplaceException('The connected Salesforce user does not have permission to create partner marketplace orders.');
        }
    }
}
