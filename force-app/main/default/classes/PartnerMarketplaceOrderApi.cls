@RestResource(urlMapping='/marketplace/orders/*')
global with sharing class PartnerMarketplaceOrderApi {
    global class RequestBody {
        global Id customerId;
        global String requestKey;
        global String discountCode;
        global List<LineInput> items;
    }

    global class LineInput {
        global Id productId;
        global Id partnerProductId;
        global Decimal quantity;
    }

    global class ResponseBody {
        global Id orderId;
        global String orderNumber;
        global String status;
        global String approvalStatus;
        global Decimal total;
        global String invoiceStatus;
    }

    @HttpPost
    global static void createOrder() {
        RestResponse response = RestContext.response;
        Savepoint transactionSavepoint = Database.setSavepoint();
        try {
            RequestBody body = (RequestBody)JSON.deserialize(RestContext.request.requestBody.toString(), RequestBody.class);
            List<PartnerMarketplaceOrderService.LineInput> lines = new List<PartnerMarketplaceOrderService.LineInput>();
            if (body.items != null) {
                for (LineInput input : body.items) {
                    PartnerMarketplaceOrderService.LineInput line = new PartnerMarketplaceOrderService.LineInput();
                    line.productId = input.productId;
                    line.partnerProductId = input.partnerProductId;
                    line.quantity = input.quantity;
                    lines.add(line);
                }
            }
            Id orderId = PartnerMarketplaceOrderService.createOrder(body.customerId, body.requestKey, lines, body.discountCode);
            Sales_Order__c orderRecord = [
                SELECT Id, Name, Order_Status__c, Approval_Status__c, Order_Total__c, Sync_Status__c
                FROM Sales_Order__c WHERE Id = :orderId WITH USER_MODE LIMIT 1
            ];
            ResponseBody result = new ResponseBody();
            result.orderId = orderRecord.Id;
            result.orderNumber = orderRecord.Name;
            result.status = orderRecord.Order_Status__c;
            result.approvalStatus = orderRecord.Approval_Status__c;
            result.total = orderRecord.Order_Total__c;
            result.invoiceStatus = orderRecord.Sync_Status__c;
            response.statusCode = 201;
            response.responseBody = Blob.valueOf(JSON.serialize(result));
        } catch (PartnerMarketplaceOrderService.MarketplaceException e) {
            Database.rollback(transactionSavepoint);
            String message = e.getMessage();
            Integer statusCode = message != null && (message.toLowerCase().contains('stock') || message.toLowerCase().contains('available') || message.toLowerCase().contains('inventory')) ? 409 : 400;
            respondError(response, statusCode, message);
        } catch (Exception e) {
            Database.rollback(transactionSavepoint);
            String message = e.getMessage() == null ? 'Marketplace order could not be created.' : e.getMessage();
            Integer statusCode = message.toLowerCase().contains('stock') || message.toLowerCase().contains('available') || message.toLowerCase().contains('inventory') ? 409 : 400;
            respondError(response, statusCode, message);
        }
    }

    private static void respondError(RestResponse response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.responseBody = Blob.valueOf(JSON.serialize(new Map<String, String>{'error' => message}));
    }
}
