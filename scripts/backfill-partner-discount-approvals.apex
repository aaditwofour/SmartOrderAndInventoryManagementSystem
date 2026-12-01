List<Partner__c> existingHighDiscounts = [
    SELECT Id, Approval_Status__c
    FROM Partner__c
    WHERE Discount_Percent__c > 40
        AND (Approval_Status__c = null OR Approval_Status__c = 'Not Required')
];

for (Partner__c partner : existingHighDiscounts) {
    partner.Approval_Status__c = 'Pending';
}

if (!existingHighDiscounts.isEmpty()) {
    update existingHighDiscounts;
}

System.debug('Submitted ' + existingHighDiscounts.size() + ' existing high-discount partner codes for approval.');
