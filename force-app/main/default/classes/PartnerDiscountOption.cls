public class PartnerDiscountOption {
    @AuraEnabled public Id id { get; set; }
    @AuraEnabled public String name { get; set; }
    @AuraEnabled public String discountCode { get; set; }
    @AuraEnabled public Decimal discountPercent { get; set; }

    public PartnerDiscountOption(Partner__c partner) {
        id = partner.Id;
        name = partner.Name;
        discountCode = partner.Discount_Code__c;
        discountPercent = partner.Discount_Percent__c;
    }
}
