trigger PartnerDiscountTrigger on Partner__c (before insert, before update, after insert, after update) {
    if (Trigger.isBefore && Trigger.isInsert) {
        PartnerDiscountApprovalHandler.beforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        PartnerDiscountApprovalHandler.beforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        PartnerDiscountApprovalHandler.afterInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        PartnerDiscountApprovalHandler.afterUpdate(Trigger.new, Trigger.oldMap);
    }
}
