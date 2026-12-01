@IsTest
private class DiscountApprovalSubmissionQueueableTest {
    @IsTest
    static void emptyPartnerSetDoesNothing() {
        Test.startTest();
        System.enqueueJob(new DiscountApprovalSubmissionQueueable(null));
        System.enqueueJob(new DiscountApprovalSubmissionQueueable(new Set<Id>()));
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM ProcessInstance]);
    }

    @IsTest
    static void submitsPendingPartnerDiscount() {
        Partner__c partner = new Partner__c(
            Name='Queueable Partner',
            Discount_Code__c='QUEUE50',
            Discount_Percent__c=50
        );
        Test.startTest();
        insert partner;
        Test.stopTest();

        System.assertEquals(1, [
            SELECT COUNT() FROM ProcessInstance
            WHERE TargetObjectId=:partner.Id AND Status='Pending'
        ]);
    }
}
