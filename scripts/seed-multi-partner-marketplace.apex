// Seed the specified demonstration offers without changing Product__c prices or stock.
// Existing seller/product pairs are preserved so rerunning this script cannot replenish used stock.

Set<String> sellerNames = new Set<String>{'Northside Tech Store', 'ValueHub Electronics'};
Map<String, Partner__c> sellersByName = new Map<String, Partner__c>();
for (Partner__c seller : [
    SELECT Id, Name, Active__c
    FROM Partner__c
    WHERE Name IN :sellerNames
]) {
    if (sellersByName.containsKey(seller.Name)) {
        throw new IllegalArgumentException('Duplicate seller name: ' + seller.Name);
    }
    sellersByName.put(seller.Name, seller);
}
if (sellersByName.size() != sellerNames.size()) {
    throw new IllegalArgumentException('Both existing sample sellers must be present before offers can be seeded.');
}
List<Partner__c> sellersToActivate = new List<Partner__c>();
for (Partner__c seller : sellersByName.values()) {
    if (seller.Active__c != true) {
        seller.Active__c = true;
        sellersToActivate.add(seller);
    }
}
if (!sellersToActivate.isEmpty()) update sellersToActivate;

Set<String> productCodes = new Set<String>{'HDR-001', 'KEY-001', 'LAP-001', 'MON-001', 'MOU-001', 'SKU-020'};
Map<String, Product__c> productsByCode = new Map<String, Product__c>();
for (Product__c product : [
    SELECT Id, Name, Product_Code__c, Active__c
    FROM Product__c
    WHERE Product_Code__c IN :productCodes
]) {
    if (productsByCode.containsKey(product.Product_Code__c)) {
        throw new IllegalArgumentException('Duplicate product SKU: ' + product.Product_Code__c);
    }
    if (product.Active__c != true) throw new IllegalArgumentException('Product is inactive: ' + product.Product_Code__c);
    productsByCode.put(product.Product_Code__c, product);
}
if (productsByCode.size() != productCodes.size()) {
    throw new IllegalArgumentException('All six existing products must be present before offers can be seeded.');
}

Set<Id> sellerIds = new Set<Id>();
for (Partner__c seller : sellersByName.values()) sellerIds.add(seller.Id);
Set<Id> productIds = new Set<Id>();
for (Product__c product : productsByCode.values()) productIds.add(product.Id);
Map<String, Partner_Product__c> existingByPair = new Map<String, Partner_Product__c>();
for (Partner_Product__c offer : [
    SELECT Id, Partner__c, Product__c
    FROM Partner_Product__c
    WHERE Partner__c IN :sellerIds AND Product__c IN :productIds
]) {
    String pairKey = String.valueOf(offer.Partner__c) + ':' + String.valueOf(offer.Product__c);
    if (existingByPair.containsKey(pairKey)) {
        throw new IllegalArgumentException('Duplicate seller/product offer exists: ' + pairKey);
    }
    existingByPair.put(pairKey, offer);
}

List<String> offerSellerNames = new List<String>{
    'Northside Tech Store', 'ValueHub Electronics',
    'Northside Tech Store', 'ValueHub Electronics',
    'Northside Tech Store', 'ValueHub Electronics',
    'Northside Tech Store', 'ValueHub Electronics',
    'Northside Tech Store', 'ValueHub Electronics',
    'Northside Tech Store', 'ValueHub Electronics'
};
List<String> offerProductCodes = new List<String>{
    'HDR-001', 'HDR-001', 'KEY-001', 'KEY-001', 'LAP-001', 'LAP-001',
    'MON-001', 'MON-001', 'MOU-001', 'MOU-001', 'SKU-020', 'SKU-020'
};
List<Decimal> offerPrices = new List<Decimal>{2450, 2500, 1450, 1500, 54500, 55000, 11800, 12000, 780, 800, 138000, 140000};
List<Decimal> offerStocks = new List<Decimal>{25, 32, 18, 26, 8, 16, 10, 12, 35, 46, 6, 50};

List<Partner_Product__c> offersToInsert = new List<Partner_Product__c>();
for (Integer index = 0; index < offerSellerNames.size(); index++) {
    Partner__c seller = sellersByName.get(offerSellerNames[index]);
    Product__c product = productsByCode.get(offerProductCodes[index]);
    String pairKey = String.valueOf(seller.Id) + ':' + String.valueOf(product.Id);
    if (existingByPair.containsKey(pairKey)) continue;
    offersToInsert.add(new Partner_Product__c(
        Partner__c=seller.Id,
        Product__c=product.Id,
        Selling_Price__c=offerPrices[index],
        Available_Stock__c=offerStocks[index],
        Is_Active__c=true
    ));
}
if (!offersToInsert.isEmpty()) insert offersToInsert;
System.debug('Created ' + offersToInsert.size() + ' marketplace offers; preserved ' + existingByPair.size() + ' existing offers and all Product__c prices and stock.');
