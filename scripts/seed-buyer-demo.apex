// Idempotent sample buyer/CRM/order data for Field & Form. Orders remain Draft:
// this creates no customer emails and consumes no inventory.
String businessKey = 'field-form-demo-business';
String individualEmail = 'individual.buyer@fieldandform.example';
String businessEmail = 'business.buyer@fieldandform.example';
String individualOrderKey = 'field-form-demo-individual-order';
String businessOrderKey = 'field-form-demo-business-order';

Account businessAccount;
List<Account> accounts = [SELECT Id FROM Account WHERE Website_Business_ID__c = :businessKey LIMIT 1];
if (accounts.isEmpty()) {
    businessAccount = new Account(Name='Field & Form Demo Retail', Website_Business_ID__c=businessKey);
    insert businessAccount;
} else {
    businessAccount = accounts[0];
}

Map<String, Customer__c> customersByEmail = new Map<String, Customer__c>();
for (Customer__c customer : [SELECT Id, Email__c, Portal_Contact__c FROM Customer__c WHERE Email__c IN :new Set<String>{individualEmail, businessEmail}]) {
    customersByEmail.put(customer.Email__c, customer);
}
if (!customersByEmail.containsKey(individualEmail)) {
    Customer__c individual = new Customer__c(Name='Demo Individual Buyer', Email__c=individualEmail, Customer_Type__c='Individual');
    insert individual;
    customersByEmail.put(individualEmail, individual);
}
if (!customersByEmail.containsKey(businessEmail)) {
    Customer__c business = new Customer__c(Name='Demo Business Buyer', Email__c=businessEmail, Customer_Type__c='Business', Business_Name__c='Field & Form Demo Retail');
    insert business;
    customersByEmail.put(businessEmail, business);
}

Map<String, Contact> contactsByEmail = new Map<String, Contact>();
for (Contact contactRecord : [SELECT Id, Email FROM Contact WHERE Email IN :new Set<String>{individualEmail, businessEmail}]) contactsByEmail.put(contactRecord.Email, contactRecord);
if (!contactsByEmail.containsKey(individualEmail)) {
    Contact individualContact = new Contact(FirstName='Demo', LastName='Individual Buyer', Email=individualEmail);
    insert individualContact;
    contactsByEmail.put(individualEmail, individualContact);
}
if (!contactsByEmail.containsKey(businessEmail)) {
    Contact businessContact = new Contact(FirstName='Demo', LastName='Business Buyer', Email=businessEmail, AccountId=businessAccount.Id);
    insert businessContact;
    contactsByEmail.put(businessEmail, businessContact);
}

Customer__c individualCustomer = customersByEmail.get(individualEmail);
individualCustomer.Portal_Contact__c = contactsByEmail.get(individualEmail).Id;
Customer__c businessCustomer = customersByEmail.get(businessEmail);
businessCustomer.Portal_Contact__c = contactsByEmail.get(businessEmail).Id;
update new List<Customer__c>{individualCustomer, businessCustomer};

if ([SELECT count() FROM Lead WHERE Email=:businessEmail AND IsConverted=false] == 0) {
    Lead demoLead = new Lead(FirstName='Demo', LastName='Business Buyer', Company='Field & Form Demo Retail', Email=businessEmail, Status='New', LeadSource='Web');
    Database.DMLOptions duplicateOptions = new Database.DMLOptions();
    duplicateOptions.DuplicateRuleHeader.allowSave = true;
    Database.SaveResult leadResult = Database.insert(demoLead, duplicateOptions);
    System.assert(leadResult.isSuccess(), 'Salesforce did not save the demo business Lead.');
}
String opportunityName = 'Field & Form Demo Retail - Website Order';
if ([SELECT count() FROM Opportunity WHERE AccountId=:businessAccount.Id AND Name=:opportunityName AND IsClosed=false] == 0) {
    insert new Opportunity(Name=opportunityName, AccountId=businessAccount.Id, StageName='Prospecting', CloseDate=Date.today().addDays(30), LeadSource='Web');
}

Map<String, Product__c> productsByName = new Map<String, Product__c>();
for (Product__c product : [SELECT Id, Name FROM Product__c WHERE Name IN ('Headphones', 'Keyboard') AND Active__c=true]) productsByName.put(product.Name, product);
Map<String, Partner__c> partnersByCode = new Map<String, Partner__c>();
for (Partner__c partnerRecord : [SELECT Id, Discount_Code__c, Discount_Percent__c FROM Partner__c WHERE Discount_Code__c IN ('NORTH10', 'VALUE50')]) partnersByCode.put(partnerRecord.Discount_Code__c, partnerRecord);

Map<String, Sales_Order__c> ordersByKey = new Map<String, Sales_Order__c>();
for (Sales_Order__c orderRecord : [SELECT Id, Website_Order_ID__c FROM Sales_Order__c WHERE Website_Order_ID__c IN :new Set<String>{individualOrderKey, businessOrderKey}]) ordersByKey.put(orderRecord.Website_Order_ID__c, orderRecord);
if (!ordersByKey.containsKey(individualOrderKey)) {
    Sales_Order__c individualOrder = new Sales_Order__c(Website_Order_ID__c=individualOrderKey, Customer__c=individualCustomer.Id, Portal_Contact__c=contactsByEmail.get(individualEmail).Id, Partner__c=partnersByCode.get('NORTH10').Id, Discount_Code__c='NORTH10', Discount_Percent__c=10, Order_Date__c=Date.today(), Order_Status__c='Draft');
    insert individualOrder;
    ordersByKey.put(individualOrderKey, individualOrder);
}
if (!ordersByKey.containsKey(businessOrderKey)) {
    Sales_Order__c businessOrder = new Sales_Order__c(Website_Order_ID__c=businessOrderKey, Customer__c=businessCustomer.Id, Portal_Contact__c=contactsByEmail.get(businessEmail).Id, Partner__c=partnersByCode.get('VALUE50').Id, Discount_Code__c='VALUE50', Discount_Percent__c=50, Order_Date__c=Date.today(), Order_Status__c='Draft');
    insert businessOrder;
    ordersByKey.put(businessOrderKey, businessOrder);
}

if (productsByName.containsKey('Headphones') && [SELECT count() FROM Order_Item__c WHERE Website_Order_Item_ID__c='field-form-demo-individual-item'] == 0) {
    insert new Order_Item__c(Website_Order_Item_ID__c='field-form-demo-individual-item', Sales_Order__c=ordersByKey.get(individualOrderKey).Id, Product__c=productsByName.get('Headphones').Id, Quantity__c=1);
}
if (productsByName.containsKey('Keyboard') && [SELECT count() FROM Order_Item__c WHERE Website_Order_Item_ID__c='field-form-demo-business-item'] == 0) {
    insert new Order_Item__c(Website_Order_Item_ID__c='field-form-demo-business-item', Sales_Order__c=ordersByKey.get(businessOrderKey).Id, Product__c=productsByName.get('Keyboard').Id, Quantity__c=1);
}
List<Order_Item__c> demoItems = [SELECT Id, Quantity__c FROM Order_Item__c WHERE Website_Order_Item_ID__c IN ('field-form-demo-individual-item','field-form-demo-business-item')];
if (!demoItems.isEmpty()) update demoItems;
System.debug('Field & Form demo data seed completed: individual and business buyers, standard CRM records, and draft orders.');
