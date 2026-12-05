@IsTest
private class OrderInventoryDashboardControllerTest {
    @IsTest static void dashboardReturnsLowStockAndGroupedOrders() {
        Product__c lowStock = new Product__c(
            Name='Low Stock Dashboard Product', Product_Code__c='LSD-1',
            Unit_Price__c=100, Available_Quantity__c=2, Reorder_Level__c=5, Active__c=true
        );
        Product__c healthyStock = new Product__c(
            Name='Healthy Dashboard Product', Product_Code__c='HSD-1',
            Unit_Price__c=100, Available_Quantity__c=20, Reorder_Level__c=5, Active__c=true
        );
        insert new List<Product__c>{lowStock, healthyStock};

        Customer__c customer = new Customer__c(Name='Dashboard Test Customer');
        insert customer;
        Product__c orderProduct = new Product__c(
            Name='Dashboard Order Product', Product_Code__c='DOP-1',
            Unit_Price__c=250, Available_Quantity__c=5, Reorder_Level__c=1, Active__c=true
        );
        insert orderProduct;
        Sales_Order__c orderRecord = new Sales_Order__c(
            Customer__c=customer.Id,
            Order_Date__c=Date.today(),
            Order_Status__c='Draft'
        );
        insert orderRecord;
        insert new Order_Item__c(Sales_Order__c=orderRecord.Id, Product__c=orderProduct.Id, Quantity__c=1);

        Test.startTest();
        List<OrderInventoryDashboardController.ProductSummary> lowStockResults =
            OrderInventoryDashboardController.getLowStockProducts();
        List<OrderInventoryDashboardController.OrderStatusSummary> orderResults =
            OrderInventoryDashboardController.getOrderStatusSummary();
        Test.stopTest();

        System.assertEquals(1, lowStockResults.size());
        System.assertEquals('Low Stock Dashboard Product', lowStockResults[0].name);
        System.assertEquals(1, orderResults.size());
        System.assertEquals('Draft', orderResults[0].status);
        System.assertEquals(1, orderResults[0].orderCount);
        System.assertEquals(250, orderResults[0].orderTotal);
    }

    @IsTest static void forecastAndBusinessMetricsUseProcessedPartnerSales() {
        Customer__c customer = new Customer__c(Name='Forecast Customer');
        insert customer;
        Product__c product = new Product__c(
            Name='Forecast Product', Product_Code__c='FC-1', Unit_Price__c=999,
            Available_Quantity__c=8, Reorder_Level__c=2, Active__c=true
        );
        insert product;
        Partner__c partner = new Partner__c(Name='Forecast Seller', Active__c=true, Discount_Code__c='FORECAST40', Discount_Percent__c=40, Approval_Status__c='Not Required');
        insert partner;
        Partner_Product__c offer = new Partner_Product__c(
            Partner__c=partner.Id, Product__c=product.Id, Selling_Price__c=100,
            Available_Stock__c=5, Reorder_Level__c=5, Is_Active__c=true
        );
        insert offer;
        PartnerMarketplaceOrderService.LineInput line = new PartnerMarketplaceOrderService.LineInput();
        line.productId=product.Id;
        line.partnerProductId=offer.Id;
        line.quantity=2;

        Test.startTest();
        Id orderId = PartnerMarketplaceOrderService.createOrder(customer.Id, 'forecast-dashboard-test-unique', new List<PartnerMarketplaceOrderService.LineInput>{line}, 'FORECAST40');
        List<OrderInventoryDashboardController.ForecastSummary> forecast = OrderInventoryDashboardController.getInventoryForecast(30);
        OrderInventoryDashboardController.BusinessMetrics metrics = OrderInventoryDashboardController.getBusinessMetrics(30);
        Test.stopTest();

        OrderInventoryDashboardController.ForecastSummary sellerForecast;
        for (OrderInventoryDashboardController.ForecastSummary row : forecast) {
            if (row.id == String.valueOf(offer.Id)) sellerForecast = row;
        }
        System.assertNotEquals(null, sellerForecast);
        System.assertEquals('Forecast Seller', sellerForecast.partnerName);
        System.assertEquals(2, sellerForecast.unitsSold);
        System.assertEquals(3, sellerForecast.availableStock);
        System.assertEquals(5, sellerForecast.reorderLevel);
        System.assertEquals(4, sellerForecast.suggestedReorderQuantity);
        System.assertEquals(30, sellerForecast.periodDays);
        System.assertEquals(1, metrics.processedOrders);
        System.assertEquals(120, metrics.netSales);
        System.assertEquals(1, metrics.topProducts.size());
        System.assertEquals('Forecast Product', metrics.topProducts[0].label);
        System.assertEquals(1, metrics.partnerPerformance.size());
        System.assertEquals('Forecast Seller', metrics.partnerPerformance[0].label);
        System.assertEquals(1, metrics.discountOrders);
        System.assertEquals(80, metrics.discountSavings);
        System.assertEquals(1, metrics.discountPerformance.size());
        System.assertEquals('FORECAST40', metrics.discountPerformance[0].label);
        System.assertEquals(1, metrics.monthlySales.size());
        System.assertNotEquals(null, orderId);
    }
}
