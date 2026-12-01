// Idempotent additional Field & Form demo data. Draft orders do not consume inventory or send customer emails.
String individualEmail = 'riley.sample@fieldandform.example';
String businessEmail = 'morgan.sample@fieldandform.example';
String businessKey = 'field-form-demo-business-2';
String individualOrderKey = 'field-form-demo-individual-order-2';
String businessOrderKey = 'field-form-demo-business-order-2';
String individualItemKey = 'field-form-demo-individual-item-2';
String businessItemKey = 'field-form-demo-business-item-2';

Account businessAccount;
List<Account> accountMatches = [SELECT Id FROM Account WHERE Website_Business_ID__c = :businessKey LIMIT 1];
if (accountMatches.isEmpty()) {
    businessAccount = new Account(Name='Northstar Design Studio', Website_Business_ID__c=businessKey);
    insert businessAccount;
} else {
    businessAccount = accountMatches[0];
}

Map<String, Customer__c> customersByEmail = new Map<String, Customer__c>();
for (Customer__c c : [SELECT Id, Email__c, Portal_Contact__c FROM Customer__c WHERE Email__c IN :new Set<String>{individualEmail, businessEmail}]) {
    customersByEmail.put(c.Email__c, c);
}
if (!customersByEmail.containsKey(individualEmail)) {
    Customer__c c = new Customer__c(Name='Riley Carter', Email__c=individualEmail, Customer_Type__c='Individual');
    insert c;
    customersByEmail.put(individualEmail, c);
}
if (!customersByEmail.containsKey(businessEmail)) {
    Customer__c c = new Customer__c(Name='Morgan Lee', Email__c=businessEmail, Customer_Type__c='Business', Business_Name__c='Northstar Design Studio');
    insert c;
    customersByEmail.put(businessEmail, c);
}

Map<String, Contact> contactsByEmail = new Map<String, Contact>();
for (Contact c : [SELECT Id, Email FROM Contact WHERE Email IN :new Set<String>{individualEmail, businessEmail}]) contactsByEmail.put(c.Email, c);
if (!contactsByEmail.containsKey(individualEmail)) {
    Contact c = new Contact(FirstName='Riley', LastName='Carter', Email=individualEmail);
    insert c;
    contactsByEmail.put(individualEmail, c);
}
if (!contactsByEmail.containsKey(businessEmail)) {
    Contact c = new Contact(FirstName='Morgan', LastName='Lee', Email=businessEmail, AccountId=businessAccount.Id);
    insert c;
    contactsByEmail.put(businessEmail, c);
}
Customer__c individualCustomer = customersByEmail.get(individualEmail);
individualCustomer.Portal_Contact__c = contactsByEmail.get(individualEmail).Id;
Customer__c businessCustomer = customersByEmail.get(businessEmail);
businessCustomer.Portal_Contact__c = contactsByEmail.get(businessEmail).Id;
update new List<Customer__c>{individualCustomer, businessCustomer};

if ([SELECT COUNT() FROM Lead WHERE Email=:businessEmail AND IsConverted=false] == 0) {
    Lead demoLead = new Lead(FirstName='Morgan', LastName='Lee', Company='Northstar Design Studio', Email=businessEmail, Status='New', LeadSource='Web');
    Database.DMLOptions duplicateOptions = new Database.DMLOptions();
    duplicateOptions.DuplicateRuleHeader.allowSave = true;
    Database.SaveResult result = Database.insert(demoLead, duplicateOptions);
    if (!result.isSuccess()) throw new IllegalArgumentException('Could not create the sample business lead.');
}
String opportunityName = 'Northstar Design Studio - Website Order';
if ([SELECT COUNT() FROM Opportunity WHERE AccountId=:businessAccount.Id AND Name=:opportunityName AND IsClosed=false] == 0) {
    insert new Opportunity(Name=opportunityName, AccountId=businessAccount.Id, StageName='Prospecting', CloseDate=Date.today().addDays(30), LeadSource='Web');
}

Campaign offersCampaign;
List<Campaign> campaignMatches = [SELECT Id FROM Campaign WHERE Name='Field & Form Partner Offers' LIMIT 1];
if (!campaignMatches.isEmpty()) {
    offersCampaign = campaignMatches[0];
    List<Lead> demoLeads = [SELECT Id FROM Lead WHERE Email=:businessEmail AND IsConverted=false LIMIT 1];
    if (!demoLeads.isEmpty() && [SELECT COUNT() FROM CampaignMember WHERE CampaignId=:offersCampaign.Id AND LeadId=:demoLeads[0].Id] == 0) {
        insert new CampaignMember(CampaignId=offersCampaign.Id, LeadId=demoLeads[0].Id, Status='Sent');
    }
}

Map<String, Partner__c> partnersByCode = new Map<String, Partner__c>();
for (Partner__c p : [SELECT Id, Discount_Code__c FROM Partner__c WHERE Discount_Code__c IN ('NORTH10','VALUE50')]) partnersByCode.put(p.Discount_Code__c, p);
Map<String, Product__c> productsByCode = new Map<String, Product__c>();
for (Product__c p : [SELECT Id, Product_Code__c FROM Product__c WHERE Product_Code__c IN ('HDR-001','KEY-001') AND Active__c=true]) productsByCode.put(p.Product_Code__c, p);

Map<String, Sales_Order__c> ordersByKey = new Map<String, Sales_Order__c>();
for (Sales_Order__c o : [SELECT Id, Website_Order_ID__c FROM Sales_Order__c WHERE Website_Order_ID__c IN :new Set<String>{individualOrderKey,businessOrderKey}]) ordersByKey.put(o.Website_Order_ID__c, o);
if (!ordersByKey.containsKey(individualOrderKey)) {
    Sales_Order__c o = new Sales_Order__c(Website_Order_ID__c=individualOrderKey, Customer__c=individualCustomer.Id, Portal_Contact__c=contactsByEmail.get(individualEmail).Id, Partner__c=partnersByCode.get('NORTH10').Id, Discount_Code__c='NORTH10', Discount_Percent__c=10, Order_Date__c=Date.today(), Order_Status__c='Draft');
    insert o;
    ordersByKey.put(individualOrderKey, o);
}
if (!ordersByKey.containsKey(businessOrderKey)) {
    Sales_Order__c o = new Sales_Order__c(Website_Order_ID__c=businessOrderKey, Customer__c=businessCustomer.Id, Portal_Contact__c=contactsByEmail.get(businessEmail).Id, Partner__c=partnersByCode.get('VALUE50').Id, Discount_Code__c='VALUE50', Discount_Percent__c=50, Order_Date__c=Date.today(), Order_Status__c='Draft');
    insert o;
    ordersByKey.put(businessOrderKey, o);
}

if (productsByCode.containsKey('HDR-001') && [SELECT COUNT() FROM Order_Item__c WHERE Website_Order_Item_ID__c=:individualItemKey] == 0) {
    insert new Order_Item__c(Website_Order_Item_ID__c=individualItemKey, Sales_Order__c=ordersByKey.get(individualOrderKey).Id, Product__c=productsByCode.get('HDR-001').Id, Quantity__c=2);
}
if (productsByCode.containsKey('KEY-001') && [SELECT COUNT() FROM Order_Item__c WHERE Website_Order_Item_ID__c=:businessItemKey] == 0) {
    insert new Order_Item__c(Website_Order_Item_ID__c=businessItemKey, Sales_Order__c=ordersByKey.get(businessOrderKey).Id, Product__c=productsByCode.get('KEY-001').Id, Quantity__c=3);
}
System.debug('Expanded Field & Form sample data is ready. Both website orders remain Draft.');
