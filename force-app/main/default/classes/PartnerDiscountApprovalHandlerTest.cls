@IsTest
private class PartnerDiscountApprovalHandlerTest {
    @IsTest
    static void lowDiscountCodeNeedsNoApproval() {
        Partner__c partner = new Partner__c(
            Name='Standard Discount Partner',
            Discount_Code__c='STANDARD30',
            Discount_Percent__c=30
        );

        Test.startTest();
        insert partner;
        Test.stopTest();

        partner = [SELECT Approval_Status__c FROM Partner__c WHERE Id=:partner.Id];
        System.assertEquals('Not Required', partner.Approval_Status__c);
        System.assertEquals(0, [SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId=:partner.Id]);
    }

    @IsTest
    static void highDiscountCodeIsSubmittedForPartnerApproval() {
        Partner__c partner = new Partner__c(
            Name='High Discount Partner',
            Discount_Code__c='PARTNER50',
            Discount_Percent__c=50
        );

        Test.startTest();
        insert partner;
        Test.stopTest();

        partner = [SELECT Approval_Status__c FROM Partner__c WHERE Id=:partner.Id];
        System.assertEquals('Pending', partner.Approval_Status__c);
        System.assertEquals(1, [
            SELECT COUNT() FROM ProcessInstance
            WHERE TargetObjectId=:partner.Id AND Status='Pending'
        ]);
    }
}
