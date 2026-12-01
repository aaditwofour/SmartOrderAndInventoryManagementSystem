public with sharing class DiscountApprovalSubmissionQueueable implements Queueable {
    private Set<Id> partnerIds;

    public DiscountApprovalSubmissionQueueable(Set<Id> partnerIds) {
        this.partnerIds = partnerIds == null ? new Set<Id>() : partnerIds.clone();
    }

    public void execute(QueueableContext context) {
        List<Approval.ProcessRequest> requests = new List<Approval.ProcessRequest>();
        List<Partner__c> pendingPartners = [
            SELECT Id, Discount_Percent__c, Approval_Status__c
            FROM Partner__c
            WHERE Id IN :partnerIds AND Discount_Percent__c > 40 AND Approval_Status__c = 'Pending'
        ];
        Set<Id> remainingPartnerIds = new Set<Id>();
        Integer requestCount = 0;
        for (Partner__c partner : pendingPartners) {
            if (requestCount >= 100) {
                remainingPartnerIds.add(partner.Id);
                continue;
            }
            Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
            request.setObjectId(partner.Id);
            request.setProcessDefinitionNameOrId('Partner_Discount_Over_40');
            request.setSubmitterId(UserInfo.getUserId());
            request.setSkipEntryCriteria(true);
            requests.add(request);
            requestCount++;
        }
        if (!requests.isEmpty()) {
            List<Approval.ProcessResult> results = Approval.process(requests, false);
            for (Approval.ProcessResult result : results) {
                if (!result.isSuccess()) {
                    List<String> messages = new List<String>();
                    for (Database.Error error : result.getErrors()) messages.add(error.getMessage());
                    throw new ApprovalSubmissionException(String.join(messages, '; '));
                }
            }
        }
        if (!remainingPartnerIds.isEmpty()) {
            System.enqueueJob(new DiscountApprovalSubmissionQueueable(remainingPartnerIds));
        }
    }

    public class ApprovalSubmissionException extends Exception {}
}
