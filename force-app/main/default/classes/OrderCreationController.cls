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

    public static Id createOrder(Id customerId, List<OrderLineInput> lines) {
        return createOrder(customerId, lines, null);
    }

    @AuraEnabled
    public static Id createOrder(Id customerId, List<OrderLineInput> lines, String discountCode) {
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
