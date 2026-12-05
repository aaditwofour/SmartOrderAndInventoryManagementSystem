public with sharing class OrderCreationController {
    private static AuraHandledException handled(String message) {
        AuraHandledException error = new AuraHandledException(message);
        error.setMessage(message);
        return error;
    }

    @AuraEnabled(cacheable=true)
    public static List<PartnerDiscountOption> getPartnerDiscounts() {
        List<PartnerDiscountOption> options = new List<PartnerDiscountOption>();
        if (!Schema.sObjectType.Partner__c.isAccessible()) return options;
        for (Partner__c partner : [
            SELECT Id, Name, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Active__c
            FROM Partner__c
            WHERE Discount_Code__c != null
                AND (Approval_Status__c = 'Approved' OR (Approval_Status__c = 'Not Required' AND Discount_Percent__c <= 40))
            WITH USER_MODE
            ORDER BY Name
            LIMIT 200
        ]) {
            if (partner.Active__c == true) options.add(new PartnerDiscountOption(partner));
        }
        return options;
    }

    public class ProductOfferOption {
        @AuraEnabled public Id productId { get; set; }
        @AuraEnabled public Id partnerProductId { get; set; }
        @AuraEnabled public String sellerName { get; set; }
        @AuraEnabled public Decimal price { get; set; }
        @AuraEnabled public Decimal availableStock { get; set; }

        public ProductOfferOption(Id productId, Id partnerProductId, String sellerName, Decimal price, Decimal availableStock) {
            this.productId = productId;
            this.partnerProductId = partnerProductId;
            this.sellerName = sellerName;
            this.price = price;
            this.availableStock = availableStock;
        }
    }

    public class ProductCatalogItem {
        @AuraEnabled public Id productId { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String productCode { get; set; }
        @AuraEnabled public String description { get; set; }
        @AuraEnabled public String category { get; set; }
        @AuraEnabled public List<ProductOfferOption> offers { get; set; }

        public ProductCatalogItem(Product__c product) {
            productId = product.Id;
            name = product.Name;
            productCode = product.Product_Code__c;
            description = product.Description__c;
            category = product.Category__c;
            offers = new List<ProductOfferOption>();
            offers.add(new ProductOfferOption(product.Id, null, 'Store inventory', product.Unit_Price__c,
                product.Available_Quantity__c == null ? 0 : product.Available_Quantity__c));
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ProductCatalogItem> getOrderCatalog() {
        if (!Schema.sObjectType.Product__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Product_Code__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Description__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Category__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Unit_Price__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Available_Quantity__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Active__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Partner__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Selling_Price__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Available_Stock__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Is_Active__c.isAccessible()) {
            throw handled('You do not have permission to view the product catalog.');
        }
        List<Product__c> products = [
            SELECT Id, Name, Product_Code__c, Description__c, Category__c, Unit_Price__c,
                Available_Quantity__c
            FROM Product__c WHERE Active__c = true WITH USER_MODE ORDER BY Name LIMIT 200
        ];
        Map<Id, ProductCatalogItem> catalogById = new Map<Id, ProductCatalogItem>();
        List<ProductCatalogItem> catalog = new List<ProductCatalogItem>();
        for (Product__c product : products) {
            ProductCatalogItem item = new ProductCatalogItem(product);
            catalog.add(item);
            catalogById.put(product.Id, item);
        }
        if (catalogById.isEmpty()) return catalog;
        for (Partner_Product__c offer : [
            SELECT Id, Product__c, Selling_Price__c, Available_Stock__c, Partner__r.Name
            FROM Partner_Product__c
            WHERE Product__c IN :catalogById.keySet() AND Is_Active__c = true
                AND Partner__r.Active__c = true AND Selling_Price__c > 0
            WITH USER_MODE
            ORDER BY Product__c, Selling_Price__c, Partner__r.Name
            LIMIT 2000
        ]) {
            catalogById.get(offer.Product__c).offers.add(new ProductOfferOption(
                offer.Product__c, offer.Id, offer.Partner__r.Name, offer.Selling_Price__c,
                offer.Available_Stock__c == null ? 0 : offer.Available_Stock__c
            ));
        }
        return catalog;
    }

    @AuraEnabled(cacheable=true)
    public static List<ProductOfferOption> getProductOffers(Id productId) {
        if (productId == null) throw handled('Select a product.');
        if (!Schema.sObjectType.Product__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Unit_Price__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Available_Quantity__c.isAccessible()
            || !Schema.sObjectType.Product__c.fields.Active__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Product__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Partner__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Selling_Price__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Available_Stock__c.isAccessible()
            || !Schema.sObjectType.Partner_Product__c.fields.Is_Active__c.isAccessible()) {
            throw handled('You do not have permission to view product offers.');
        }
        try {
            Product__c product = [
                SELECT Id, Name, Unit_Price__c, Available_Quantity__c, Active__c
                FROM Product__c WHERE Id = :productId WITH USER_MODE LIMIT 1
            ];
            if (product.Active__c != true) throw handled(product.Name + ' is inactive.');

            List<ProductOfferOption> options = new List<ProductOfferOption>();
            options.add(new ProductOfferOption(product.Id, null, 'Store inventory', product.Unit_Price__c,
                product.Available_Quantity__c == null ? 0 : product.Available_Quantity__c));
            for (Partner_Product__c offer : [
                SELECT Id, Selling_Price__c, Available_Stock__c, Partner__r.Name
                FROM Partner_Product__c
                WHERE Product__c = :product.Id AND Is_Active__c = true
                    AND Partner__r.Active__c = true AND Selling_Price__c > 0
                WITH USER_MODE
                ORDER BY Selling_Price__c, Partner__r.Name
                LIMIT 100
            ]) {
                options.add(new ProductOfferOption(product.Id, offer.Id, offer.Partner__r.Name,
                    offer.Selling_Price__c, offer.Available_Stock__c == null ? 0 : offer.Available_Stock__c));
            }
            return options;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw handled('Product offers could not be loaded. Check the product and your access.');
        }
    }

    public static Id createOrder(Id customerId, List<OrderLineInput> lines) {
        return createOrder(customerId, lines, null);
    }

    @AuraEnabled
    public static Id createOrder(Id customerId, List<OrderLineInput> lines, String discountCode) {
        Boolean hasPartnerOffer = false;
        Boolean hasStoreInventory = false;
        if (lines != null) {
            for (OrderLineInput line : lines) {
                if (line != null && line.partnerProductId != null) hasPartnerOffer = true;
                else hasStoreInventory = true;
            }
        }
        if (hasPartnerOffer) {
            if (hasStoreInventory) throw handled('Store inventory and partner offers must be submitted as separate orders.');
            List<PartnerMarketplaceOrderService.LineInput> marketplaceLines = new List<PartnerMarketplaceOrderService.LineInput>();
            for (OrderLineInput line : lines) {
                PartnerMarketplaceOrderService.LineInput marketplaceLine = new PartnerMarketplaceOrderService.LineInput();
                marketplaceLine.productId = line.productId;
                marketplaceLine.partnerProductId = line.partnerProductId;
                marketplaceLine.quantity = line.quantity;
                marketplaceLines.add(marketplaceLine);
            }
            String requestKey = 'ORDER-ENTRY-' + EncodingUtil.convertToHex(Crypto.generateAesKey(128));
            try {
                return PartnerMarketplaceOrderService.createOrder(customerId, requestKey, marketplaceLines, discountCode);
            } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
                throw handled(e.getMessage());
            }
        }
        if (!Schema.sObjectType.Customer__c.isAccessible()
            || !Schema.sObjectType.Product__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Customer__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Date__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Order_Status__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Inventory_Source__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Product__c.isCreateable()
            || !Schema.sObjectType.Order_Item__c.fields.Quantity__c.isCreateable()) {
            throw handled('You do not have permission to create customer orders.');
        }
        if (customerId == null) throw handled('Select a customer.');
        if (lines == null || lines.isEmpty()) throw handled('Add at least one product.');

        String normalizedCode = String.isBlank(discountCode) ? null : discountCode.trim().toUpperCase();
        if (normalizedCode != null && (
            !Schema.sObjectType.Partner__c.isAccessible()
            || !Schema.sObjectType.Sales_Order__c.fields.Partner__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Discount_Code__c.isCreateable()
            || !Schema.sObjectType.Sales_Order__c.fields.Discount_Percent__c.isCreateable()
        )) {
            throw handled('You do not have permission to apply partner discount codes.');
        }

        Set<Id> productIds = new Set<Id>();
        for (OrderLineInput line : lines) {
            if (line == null || line.productId == null || line.quantity == null || line.quantity <= 0) {
                throw handled('Each order line needs a product and a quantity greater than zero.');
            }
            productIds.add(line.productId);
        }

        try {
            Customer__c customer = [SELECT Id FROM Customer__c WHERE Id=:customerId WITH USER_MODE LIMIT 1];
            Map<Id, Product__c> products = new Map<Id, Product__c>([
                SELECT Id, Name, Unit_Price__c, Active__c, Partner__c
                FROM Product__c WHERE Id IN :productIds WITH USER_MODE
            ]);
            if (products.size() != productIds.size()) throw handled('One or more products are unavailable.');
            for (Product__c product : products.values()) {
                if (product.Active__c != true) throw handled(product.Name + ' is inactive.');
            }

            Partner__c selectedPartner = null;
            if (normalizedCode != null) {
                List<Partner__c> partners = [
                    SELECT Id, Discount_Code__c, Discount_Percent__c, Approval_Status__c, Active__c
                    FROM Partner__c
                    WHERE Discount_Code__c = :normalizedCode
                    WITH USER_MODE
                    LIMIT 2
                ];
                if (partners.size() != 1) throw handled('That partner discount code is invalid.');
                selectedPartner = partners[0];
                if (selectedPartner.Active__c != true) throw handled('That partner discount code is inactive.');
                if (selectedPartner.Approval_Status__c == 'Pending') {
                    throw handled('That partner discount code is awaiting approval. Please try again later.');
                }
                if (selectedPartner.Approval_Status__c == 'Rejected') {
                    throw handled('That partner discount code was not approved.');
                }
                if (selectedPartner.Discount_Percent__c != null
                    && selectedPartner.Discount_Percent__c > 40
                    && selectedPartner.Approval_Status__c != 'Approved') {
                    throw handled('That partner discount code is awaiting approval. Please try again later.');
                }
                if (selectedPartner.Approval_Status__c != 'Approved' && selectedPartner.Approval_Status__c != 'Not Required') {
                    throw handled('That partner discount code was not approved.');
                }
                for (Product__c product : products.values()) {
                    if (product.Partner__c != null && product.Partner__c != selectedPartner.Id) {
                        throw handled('The discount code does not apply to every product in this order.');
                    }
                }
            }

            Sales_Order__c orderRecord = new Sales_Order__c(
                Customer__c=customer.Id,
                Order_Date__c=Date.today(),
                Order_Status__c='Draft',
                Inventory_Source__c='Global_Product_Inventory',
                Partner__c=selectedPartner == null ? null : selectedPartner.Id,
                Discount_Code__c=selectedPartner == null ? null : normalizedCode,
                Discount_Percent__c=selectedPartner == null ? 0 : (selectedPartner.Discount_Percent__c == null ? 0 : selectedPartner.Discount_Percent__c)
            );
            insert as user orderRecord;

            List<Order_Item__c> orderItems = new List<Order_Item__c>();
            for (OrderLineInput line : lines) {
                orderItems.add(new Order_Item__c(
                    Sales_Order__c=orderRecord.Id,
                    Product__c=line.productId,
                    Quantity__c=line.quantity
                ));
            }
            insert as user orderItems;

            orderRecord.Order_Status__c='Submitted';
            update as user orderRecord;
            return orderRecord.Id;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw handled('Order could not be created: ' + e.getMessage());
        }
    }
}
