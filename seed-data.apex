// Idempotent catalog and customer seed for the Field & Form sample snapshot.
// Existing products are left untouched so rerunning this file cannot reset live inventory.

String campaignName = 'Field & Form Partner Offers';
List<Campaign> campaignMatches = [SELECT Id FROM Campaign WHERE Name=:campaignName LIMIT 2];
if (campaignMatches.size() > 1) throw new IllegalArgumentException('Duplicate sample campaign name: ' + campaignName);
Campaign offersCampaign;
if (campaignMatches.isEmpty()) {
    offersCampaign = new Campaign(Name=campaignName, Status='In Progress', StartDate=Date.newInstance(2026, 11, 24), EndDate=Date.newInstance(2027, 12, 31), IsActive=true);
    insert offersCampaign;
} else {
    offersCampaign = campaignMatches[0];
    offersCampaign.Status = 'In Progress';
    offersCampaign.StartDate = Date.newInstance(2026, 11, 24);
    offersCampaign.EndDate = Date.newInstance(2027, 12, 31);
    offersCampaign.IsActive = true;
    update offersCampaign;
}

Map<String, Partner__c> partnersByCode = new Map<String, Partner__c>();
for (Partner__c p : [SELECT Id, Name, Discount_Code__c, Discount_Percent__c, Campaign__c FROM Partner__c WHERE Discount_Code__c IN ('NORTH10','VALUE50')]) {
    if (partnersByCode.containsKey(p.Discount_Code__c)) throw new IllegalArgumentException('Duplicate partner discount code: ' + p.Discount_Code__c);
    partnersByCode.put(p.Discount_Code__c, p);
}
List<Partner__c> partnersToInsert = new List<Partner__c>();
List<Partner__c> partnersToUpdate = new List<Partner__c>();
if (!partnersByCode.containsKey('NORTH10')) partnersToInsert.add(new Partner__c(Name='Northside Tech Store', Discount_Code__c='NORTH10', Discount_Percent__c=10, Campaign__c=offersCampaign.Id));
else {
    Partner__c p = partnersByCode.get('NORTH10');
    p.Name = 'Northside Tech Store'; p.Discount_Percent__c = 10; p.Campaign__c = offersCampaign.Id;
    partnersToUpdate.add(p);
}
if (!partnersByCode.containsKey('VALUE50')) partnersToInsert.add(new Partner__c(Name='ValueHub Electronics', Discount_Code__c='VALUE50', Discount_Percent__c=50, Campaign__c=offersCampaign.Id));
else {
    Partner__c p = partnersByCode.get('VALUE50');
    p.Name = 'ValueHub Electronics'; p.Discount_Percent__c = 50; p.Campaign__c = offersCampaign.Id;
    partnersToUpdate.add(p);
}
if (!partnersToInsert.isEmpty()) insert partnersToInsert;
if (!partnersToUpdate.isEmpty()) update partnersToUpdate;
for (Partner__c p : partnersToInsert) partnersByCode.put(p.Discount_Code__c, p);

Map<String, Product__c> productsByCode = new Map<String, Product__c>();
for (Product__c p : [SELECT Id, Product_Code__c, Name, Unit_Price__c, Reorder_Level__c, Active__c, Partner__c FROM Product__c WHERE Product_Code__c IN ('HDR-001','KEY-001','LAP-001','MON-001','MOU-001','SKU-020')]) {
    if (productsByCode.containsKey(p.Product_Code__c)) throw new IllegalArgumentException('Duplicate product code: ' + p.Product_Code__c);
    productsByCode.put(p.Product_Code__c, p);
}
List<Product__c> productsToInsert = new List<Product__c>();
List<Product__c> productsToUpdate = new List<Product__c>();
if (!productsByCode.containsKey('HDR-001')) productsToInsert.add(new Product__c(Product_Code__c='HDR-001', Name='Headphones', Unit_Price__c=2500, Available_Quantity__c=32, Reorder_Level__c=10, Active__c=true, Partner__c=partnersByCode.get('NORTH10').Id));
if (!productsByCode.containsKey('KEY-001')) productsToInsert.add(new Product__c(Product_Code__c='KEY-001', Name='Keyboard', Unit_Price__c=1500, Available_Quantity__c=26, Reorder_Level__c=5, Active__c=true, Partner__c=partnersByCode.get('VALUE50').Id));
if (!productsByCode.containsKey('LAP-001')) productsToInsert.add(new Product__c(Product_Code__c='LAP-001', Name='Laptop', Unit_Price__c=55000, Available_Quantity__c=16, Reorder_Level__c=5, Active__c=true));
if (!productsByCode.containsKey('MON-001')) productsToInsert.add(new Product__c(Product_Code__c='MON-001', Name='Monitor', Unit_Price__c=12000, Available_Quantity__c=12, Reorder_Level__c=5, Active__c=true));
if (!productsByCode.containsKey('MOU-001')) productsToInsert.add(new Product__c(Product_Code__c='MOU-001', Name='Mouse', Unit_Price__c=800, Available_Quantity__c=46, Reorder_Level__c=10, Active__c=true));
if (!productsByCode.containsKey('SKU-020')) productsToInsert.add(new Product__c(Product_Code__c='SKU-020', Name='RAM', Unit_Price__c=140000, Available_Quantity__c=50, Reorder_Level__c=2, Active__c=true));
for (Product__c p : productsByCode.values()) {
    if (p.Product_Code__c == 'HDR-001') { p.Name='Headphones'; p.Unit_Price__c=2500; p.Reorder_Level__c=10; p.Active__c=true; if (p.Partner__c == null) p.Partner__c=partnersByCode.get('NORTH10').Id; }
    if (p.Product_Code__c == 'KEY-001') { p.Name='Keyboard'; p.Unit_Price__c=1500; p.Reorder_Level__c=5; p.Active__c=true; if (p.Partner__c == null) p.Partner__c=partnersByCode.get('VALUE50').Id; }
    if (p.Product_Code__c == 'LAP-001') { p.Name='Laptop'; p.Unit_Price__c=55000; p.Reorder_Level__c=5; p.Active__c=true; }
    if (p.Product_Code__c == 'MON-001') { p.Name='Monitor'; p.Unit_Price__c=12000; p.Reorder_Level__c=5; p.Active__c=true; }
    if (p.Product_Code__c == 'MOU-001') { p.Name='Mouse'; p.Unit_Price__c=800; p.Reorder_Level__c=10; p.Active__c=true; }
    if (p.Product_Code__c == 'SKU-020') { p.Name='RAM'; p.Unit_Price__c=140000; p.Reorder_Level__c=2; p.Active__c=true; }
    productsToUpdate.add(p);
}
if (!productsToInsert.isEmpty()) insert productsToInsert;
if (!productsToUpdate.isEmpty()) update productsToUpdate;

Map<String, Customer__c> customersByEmail = new Map<String, Customer__c>();
for (Customer__c c : [SELECT Id, Name, Email__c, Customer_Type__c, Business_Name__c FROM Customer__c WHERE Email__c IN :new Set<String>{
    'qa-checkout-20261124@fieldandform.example',
    'discount-qa-20261124@fieldandform.example',
    'individual.buyer@fieldandform.example',
    'business.buyer@fieldandform.example',
    'riley.sample@fieldandform.example',
    'morgan.sample@fieldandform.example'
}]) customersByEmail.put(c.Email__c, c);

List<Customer__c> customersToInsert = new List<Customer__c>();
List<Customer__c> customersToUpdate = new List<Customer__c>();
if (!customersByEmail.containsKey('qa-checkout-20261124@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Codex Checkout QA', Email__c='qa-checkout-20261124@fieldandform.example', Customer_Type__c='Individual'));
if (!customersByEmail.containsKey('discount-qa-20261124@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Codex Discount QA', Email__c='discount-qa-20261124@fieldandform.example', Customer_Type__c='Individual'));
if (!customersByEmail.containsKey('individual.buyer@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Demo Individual Buyer', Email__c='individual.buyer@fieldandform.example', Customer_Type__c='Individual'));
if (!customersByEmail.containsKey('business.buyer@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Demo Business Buyer', Email__c='business.buyer@fieldandform.example', Customer_Type__c='Business', Business_Name__c='Field & Form Demo Retail'));
if (!customersByEmail.containsKey('riley.sample@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Riley Carter', Email__c='riley.sample@fieldandform.example', Customer_Type__c='Individual'));
if (!customersByEmail.containsKey('morgan.sample@fieldandform.example')) customersToInsert.add(new Customer__c(Name='Morgan Lee', Email__c='morgan.sample@fieldandform.example', Customer_Type__c='Business', Business_Name__c='Northstar Design Studio'));
Map<String, Customer__c> customerSnapshot = new Map<String, Customer__c>();
for (Customer__c c : customersByEmail.values()) customerSnapshot.put(c.Email__c, c);
if (customerSnapshot.containsKey('qa-checkout-20261124@fieldandform.example')) { Customer__c c=customerSnapshot.get('qa-checkout-20261124@fieldandform.example'); c.Name='Codex Checkout QA'; c.Customer_Type__c='Individual'; c.Business_Name__c=null; customersToUpdate.add(c); }
if (customerSnapshot.containsKey('discount-qa-20261124@fieldandform.example')) { Customer__c c=customerSnapshot.get('discount-qa-20261124@fieldandform.example'); c.Name='Codex Discount QA'; c.Customer_Type__c='Individual'; c.Business_Name__c=null; customersToUpdate.add(c); }
if (customerSnapshot.containsKey('individual.buyer@fieldandform.example')) { Customer__c c=customerSnapshot.get('individual.buyer@fieldandform.example'); c.Name='Demo Individual Buyer'; c.Customer_Type__c='Individual'; c.Business_Name__c=null; customersToUpdate.add(c); }
if (customerSnapshot.containsKey('business.buyer@fieldandform.example')) { Customer__c c=customerSnapshot.get('business.buyer@fieldandform.example'); c.Name='Demo Business Buyer'; c.Customer_Type__c='Business'; c.Business_Name__c='Field & Form Demo Retail'; customersToUpdate.add(c); }
if (customerSnapshot.containsKey('riley.sample@fieldandform.example')) { Customer__c c=customerSnapshot.get('riley.sample@fieldandform.example'); c.Name='Riley Carter'; c.Customer_Type__c='Individual'; c.Business_Name__c=null; customersToUpdate.add(c); }
if (customerSnapshot.containsKey('morgan.sample@fieldandform.example')) { Customer__c c=customerSnapshot.get('morgan.sample@fieldandform.example'); c.Name='Morgan Lee'; c.Customer_Type__c='Business'; c.Business_Name__c='Northstar Design Studio'; customersToUpdate.add(c); }
if (!customersToInsert.isEmpty()) insert customersToInsert;
if (!customersToUpdate.isEmpty()) update customersToUpdate;
System.debug('Catalog, partner, campaign, and six sample customer records are ready. Existing product inventory was preserved.');
