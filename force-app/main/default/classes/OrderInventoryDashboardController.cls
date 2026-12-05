public with sharing class OrderInventoryDashboardController {
    public class ForecastSummary {
        @AuraEnabled public String id { get; set; }
        @AuraEnabled public String productName { get; set; }
        @AuraEnabled public String productCode { get; set; }
        @AuraEnabled public String partnerName { get; set; }
        @AuraEnabled public String inventorySource { get; set; }
        @AuraEnabled public Decimal unitsSold { get; set; }
        @AuraEnabled public Decimal averageDailySales { get; set; }
        @AuraEnabled public Decimal availableStock { get; set; }
        @AuraEnabled public Decimal reorderLevel { get; set; }
        @AuraEnabled public Integer daysUntilStockout { get; set; }
        @AuraEnabled public Integer suggestedReorderQuantity { get; set; }
        @AuraEnabled public String stockStatus { get; set; }
        @AuraEnabled public Integer periodDays { get; set; }
    }

    public class MetricRow {
        @AuraEnabled public String label { get; set; }
        @AuraEnabled public Decimal value { get; set; }
        @AuraEnabled public Decimal secondaryValue { get; set; }
        @AuraEnabled public Integer count { get; set; }

        public MetricRow(String label, Decimal value, Decimal secondaryValue, Integer count) {
            this.label = label;
            this.value = value;
            this.secondaryValue = secondaryValue;
            this.count = count;
        }
    }

    public class BusinessMetrics {
        @AuraEnabled public Integer periodDays { get; set; }
        @AuraEnabled public Decimal netSales { get; set; }
        @AuraEnabled public Integer processedOrders { get; set; }
        @AuraEnabled public Decimal inventoryValue { get; set; }
        @AuraEnabled public Integer discountOrders { get; set; }
        @AuraEnabled public Decimal discountSavings { get; set; }
        @AuraEnabled public List<MetricRow> monthlySales { get; set; }
        @AuraEnabled public List<MetricRow> topProducts { get; set; }
        @AuraEnabled public List<MetricRow> partnerPerformance { get; set; }
        @AuraEnabled public List<MetricRow> discountPerformance { get; set; }
    }
    public class ProductSummary {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String productCode { get; set; }
        @AuraEnabled public Decimal availableQuantity { get; set; }
        @AuraEnabled public Decimal reorderLevel { get; set; }

        public ProductSummary(Product__c product) {
            id = product.Id;
            name = product.Name;
            productCode = product.Product_Code__c;
            availableQuantity = product.Available_Quantity__c;
            reorderLevel = product.Reorder_Level__c;
        }
    }

    public class OrderStatusSummary {
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public Integer orderCount { get; set; }
        @AuraEnabled public Decimal orderTotal { get; set; }

        public OrderStatusSummary(String status, Integer orderCount, Decimal orderTotal) {
            this.status = status;
            this.orderCount = orderCount;
            this.orderTotal = orderTotal;
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ProductSummary> getLowStockProducts() {
        List<ProductSummary> results = new List<ProductSummary>();
        for (Product__c product : [
            SELECT Id, Name, Product_Code__c, Available_Quantity__c, Reorder_Level__c
            FROM Product__c
            WHERE Active__c = true AND Low_Stock__c = true
            WITH USER_MODE
            ORDER BY Available_Quantity__c ASC
            LIMIT 10
        ]) {
            results.add(new ProductSummary(product));
        }
        return results;
    }

    @AuraEnabled(cacheable=true)
    public static List<OrderStatusSummary> getOrderStatusSummary() {
        List<OrderStatusSummary> results = new List<OrderStatusSummary>();
        for (AggregateResult groupedOrder : [
            SELECT Order_Status__c status, COUNT(Id) orderCount, SUM(Order_Total__c) orderTotal
            FROM Sales_Order__c
            WITH USER_MODE
            GROUP BY Order_Status__c
            ORDER BY Order_Status__c
        ]) {
            results.add(new OrderStatusSummary(
                (String)groupedOrder.get('status'),
                (Integer)groupedOrder.get('orderCount'),
                (Decimal)groupedOrder.get('orderTotal')
            ));
        }
        return results;
    }

    @AuraEnabled(cacheable=true)
    public static List<ForecastSummary> getInventoryForecast(Integer requestedDays) {
        Integer days = normalizePeriod(requestedDays);
        Date startDate = Date.today().addDays(1 - days);
        Date endDate = Date.today();
        Map<String, Decimal> soldByInventory = new Map<String, Decimal>();
        for (AggregateResult row : [
            SELECT Product__c, Partner_Product__c, SUM(Quantity__c) totalUnits
            FROM Order_Item__c
            WHERE Sales_Order__r.Inventory_Processed__c = true
                AND Sales_Order__r.Order_Date__c >= :startDate
                AND Sales_Order__r.Order_Date__c <= :endDate
            WITH USER_MODE
            GROUP BY Product__c, Partner_Product__c
        ]) {
            String key = forecastKey((Id)row.get('Product__c'), (Id)row.get('Partner_Product__c'));
            soldByInventory.put(key, (Decimal)row.get('totalUnits'));
        }

        List<ForecastSummary> results = new List<ForecastSummary>();
        for (Product__c product : [
            SELECT Id, Name, Product_Code__c, Available_Quantity__c, Reorder_Level__c
            FROM Product__c WHERE Active__c = true WITH USER_MODE ORDER BY Name LIMIT 2000
        ]) {
            results.add(makeForecast(product, null, soldByInventory.get(forecastKey(product.Id, null)), days));
        }
        for (Partner_Product__c offer : [
            SELECT Id, Product__c, Product__r.Name, Product__r.Product_Code__c,
                Partner__r.Name, Available_Stock__c, Reorder_Level__c
            FROM Partner_Product__c
            WHERE Is_Active__c = true AND Partner__r.Active__c = true AND Product__r.Active__c = true
            WITH USER_MODE ORDER BY Product__r.Name, Partner__r.Name LIMIT 5000
        ]) {
            results.add(makeForecast(offer.Product__r, offer, soldByInventory.get(forecastKey(offer.Product__c, offer.Id)), days));
        }
        return results;
    }

    @AuraEnabled(cacheable=true)
    public static BusinessMetrics getBusinessMetrics(Integer requestedDays) {
        Integer days = normalizePeriod(requestedDays);
        Date startDate = Date.today().addDays(1 - days);
        Date yearStart = Date.today().addMonths(-11).toStartOfMonth();
        Date endDate = Date.today();
        BusinessMetrics metrics = new BusinessMetrics();
        metrics.periodDays = days;
        metrics.netSales = 0;
        metrics.processedOrders = 0;
        metrics.inventoryValue = 0;
        metrics.discountOrders = 0;
        metrics.discountSavings = 0;
        metrics.monthlySales = new List<MetricRow>();
        metrics.topProducts = new List<MetricRow>();
        metrics.partnerPerformance = new List<MetricRow>();
        metrics.discountPerformance = new List<MetricRow>();

        for (AggregateResult row : [
            SELECT COUNT(Id) orderCount, SUM(Order_Total__c) sales
            FROM Sales_Order__c
            WHERE Inventory_Processed__c = true AND Order_Date__c >= :startDate AND Order_Date__c <= :endDate
            WITH USER_MODE
        ]) {
            metrics.processedOrders = (Integer)row.get('orderCount');
            metrics.netSales = (Decimal)row.get('sales') == null ? 0 : (Decimal)row.get('sales');
        }
        for (AggregateResult row : [
            SELECT CALENDAR_YEAR(Order_Date__c) salesYear, CALENDAR_MONTH(Order_Date__c) salesMonth,
                SUM(Order_Total__c) sales, COUNT(Id) orderCount
            FROM Sales_Order__c
            WHERE Inventory_Processed__c = true AND Order_Date__c >= :yearStart AND Order_Date__c <= :endDate
            WITH USER_MODE
            GROUP BY CALENDAR_YEAR(Order_Date__c), CALENDAR_MONTH(Order_Date__c)
            ORDER BY CALENDAR_YEAR(Order_Date__c), CALENDAR_MONTH(Order_Date__c)
        ]) {
            metrics.monthlySales.add(new MetricRow(
                String.valueOf(row.get('salesYear')) + '-' + (Integer.valueOf(String.valueOf(row.get('salesMonth'))) < 10 ? '0' : '') + String.valueOf(row.get('salesMonth')),
                (Decimal)row.get('sales'), null, (Integer)row.get('orderCount')
            ));
        }
        for (AggregateResult row : [
            SELECT Product__c, Product__r.Name productName, SUM(Quantity__c) units, SUM(Discounted_Line_Total__c) sales
            FROM Order_Item__c
            WHERE Sales_Order__r.Inventory_Processed__c = true AND Sales_Order__r.Order_Date__c >= :startDate
                AND Sales_Order__r.Order_Date__c <= :endDate
            WITH USER_MODE
            GROUP BY Product__c, Product__r.Name ORDER BY SUM(Quantity__c) DESC LIMIT 10
        ]) {
            metrics.topProducts.add(new MetricRow((String)row.get('productName'), (Decimal)row.get('units'), (Decimal)row.get('sales'), null));
        }
        for (AggregateResult row : [
            SELECT Partner__c, Partner__r.Name partnerName, SUM(Quantity__c) units, SUM(Discounted_Line_Total__c) sales, COUNT(Id) lines
            FROM Order_Item__c
            WHERE Partner__c != null AND Sales_Order__r.Inventory_Processed__c = true
                AND Sales_Order__r.Order_Date__c >= :startDate AND Sales_Order__r.Order_Date__c <= :endDate
            WITH USER_MODE
            GROUP BY Partner__c, Partner__r.Name ORDER BY SUM(Discounted_Line_Total__c) DESC LIMIT 100
        ]) {
            metrics.partnerPerformance.add(new MetricRow((String)row.get('partnerName'), (Decimal)row.get('sales'), (Decimal)row.get('units'), (Integer)row.get('lines')));
        }
        for (Product__c product : [
            SELECT Available_Quantity__c, Unit_Price__c FROM Product__c WHERE Active__c = true WITH USER_MODE LIMIT 2000
        ]) {
            metrics.inventoryValue += (product.Available_Quantity__c == null ? 0 : product.Available_Quantity__c)
                * (product.Unit_Price__c == null ? 0 : product.Unit_Price__c);
        }
        for (Partner_Product__c offer : [
            SELECT Available_Stock__c, Selling_Price__c FROM Partner_Product__c
            WHERE Is_Active__c = true AND Partner__r.Active__c = true AND Product__r.Active__c = true
            WITH USER_MODE LIMIT 5000
        ]) {
            metrics.inventoryValue += (offer.Available_Stock__c == null ? 0 : offer.Available_Stock__c)
                * (offer.Selling_Price__c == null ? 0 : offer.Selling_Price__c);
        }
        for (AggregateResult row : [
            SELECT Sales_Order__r.Discount_Code__c discountCode,
                COUNT_DISTINCT(Sales_Order__c) discountedOrders,
                SUM(Line_Total__c) grossSales, SUM(Discounted_Line_Total__c) netSales
            FROM Order_Item__c
            WHERE Sales_Order__r.Inventory_Processed__c = true
                AND Sales_Order__r.Discount_Code__c != null
                AND Sales_Order__r.Order_Date__c >= :startDate
                AND Sales_Order__r.Order_Date__c <= :endDate
            WITH USER_MODE
            GROUP BY Sales_Order__r.Discount_Code__c
        ]) {
            String code = (String)row.get('discountCode');
            Decimal grossSales = row.get('grossSales') == null ? 0 : (Decimal)row.get('grossSales');
            Decimal netSales = row.get('netSales') == null ? 0 : (Decimal)row.get('netSales');
            Decimal savings = grossSales - netSales;
            Integer orderCount = (Integer)row.get('discountedOrders');
            metrics.discountOrders += orderCount;
            metrics.discountSavings += savings;
            metrics.discountPerformance.add(new MetricRow(code, netSales, savings, orderCount));
        }
        metrics.discountPerformance.sort(new MetricRowComparator());
        return metrics;
    }

    private class MetricRowComparator implements Comparator<MetricRow> {
        public Integer compare(MetricRow left, MetricRow right) {
            return left.value == right.value ? 0 : (left.value > right.value ? -1 : 1);
        }
    }

    private static Integer normalizePeriod(Integer requestedDays) {
        return new Set<Integer>{7, 30, 90, 180, 365}.contains(requestedDays) ? requestedDays : 30;
    }

    private static String forecastKey(Id productId, Id offerId) {
        return String.valueOf(productId) + ':' + String.valueOf(offerId);
    }

    private static ForecastSummary makeForecast(Product__c product, Partner_Product__c offer, Decimal sold, Integer days) {
        ForecastSummary result = new ForecastSummary();
        Decimal stock = offer == null ? product.Available_Quantity__c : offer.Available_Stock__c;
        Decimal reorder = offer == null ? product.Reorder_Level__c : offer.Reorder_Level__c;
        result.id = String.valueOf(offer == null ? product.Id : offer.Id);
        result.productName = product.Name;
        result.productCode = product.Product_Code__c;
        result.partnerName = offer == null ? null : offer.Partner__r.Name;
        result.inventorySource = offer == null ? 'Global product inventory' : 'Partner offer';
        result.unitsSold = sold == null ? 0 : sold;
        Decimal dailyRate = result.unitsSold / days;
        result.averageDailySales = dailyRate.setScale(2);
        result.availableStock = stock == null ? 0 : stock;
        result.reorderLevel = reorder == null ? 0 : reorder;
        result.periodDays = days;
        if (dailyRate > 0) {
            result.daysUntilStockout = (result.availableStock / dailyRate).setScale(0, System.RoundingMode.CEILING).intValue();
        }
        Decimal targetStock = result.unitsSold + result.reorderLevel;
        Decimal reorderQuantity = targetStock - result.availableStock;
        result.suggestedReorderQuantity = reorderQuantity <= 0 ? 0 : reorderQuantity.setScale(0, System.RoundingMode.CEILING).intValue();
        result.stockStatus = result.availableStock <= 0 || (result.daysUntilStockout != null && result.daysUntilStockout <= 7)
            ? 'Critical'
            : (result.availableStock <= result.reorderLevel || (result.daysUntilStockout != null && result.daysUntilStockout <= 14) ? 'Low' : 'Healthy');
        return result;
    }
}
