public with sharing class PartnerDiscountApprovalHandler {
    @TestVisible private static final Decimal HIGH_DISCOUNT_THRESHOLD = 40;

    public static void beforeInsert(List<Partner__c> records) {
        for (Partner__c partner : records) {
            partner.Approval_Status__c = partner.Discount_Percent__c != null
                && partner.Discount_Percent__c > HIGH_DISCOUNT_THRESHOLD
                ? 'Pending'
                : 'Not Required';
        }
    }

    public static void beforeUpdate(List<Partner__c> records, Map<Id, Partner__c> oldMap) {
        for (Partner__c partner : records) {
            Partner__c prior = oldMap.get(partner.Id);
            Boolean discountChanged = partner.Discount_Percent__c != prior.Discount_Percent__c;
            Boolean needsInitialReview = partner.Discount_Percent__c != null
                && partner.Discount_Percent__c > HIGH_DISCOUNT_THRESHOLD
                && (partner.Approval_Status__c == null || partner.Approval_Status__c == 'Not Required');
            if (discountChanged || needsInitialReview) {
                partner.Approval_Status__c = partner.Discount_Percent__c != null
                    && partner.Discount_Percent__c > HIGH_DISCOUNT_THRESHOLD
                    ? 'Pending'
                    : 'Not Required';
            }
        }
    }

    public static void afterInsert(List<Partner__c> records) {
        submitPending(records, null);
    }

    public static void afterUpdate(List<Partner__c> records, Map<Id, Partner__c> oldMap) {
        submitPending(records, oldMap);
    }

    private static void submitPending(List<Partner__c> records, Map<Id, Partner__c> oldMap) {
        Set<Id> pendingPartnerIds = new Set<Id>();
        for (Partner__c partner : records) {
            Boolean newlyPending = partner.Approval_Status__c == 'Pending'
                && (oldMap == null || oldMap.get(partner.Id).Approval_Status__c != 'Pending');
            if (newlyPending) pendingPartnerIds.add(partner.Id);
        }
        if (!pendingPartnerIds.isEmpty()) System.enqueueJob(new DiscountApprovalSubmissionQueueable(pendingPartnerIds));
    }
}
