# Smart Order & Inventory Management

Salesforce DX implementation for the AI-Powered Order & Inventory Management mini project. The current org model keeps the existing `Sales_Order__c` API name and adds `Customer__c`, `Product__c`, `Order_Item__c`, and `Invoice__c`.

## Sample data snapshot

The supplied CSV snapshot is maintained locally under `data/sample-snapshot/` and is intentionally excluded from GitHub because it contains customer and lead records. Its local `README.txt` documents the snapshot date, key-based relationship mapping, and values intentionally left blank.

The Salesforce seed source is [`seed-data.apex`](seed-data.apex), which creates missing product, partner, campaign, and customer records and preserves inventory on existing products. The related buyer seeders create the Account, Contact, Lead, Opportunity, and linked Draft order examples. Run the full idempotent seed sequence from this project directory with `.\scripts\seed-project-sample-data.ps1 -TargetOrg af2org`. It adds records only when their stable email, code, or website-order keys are missing. The order examples stay Draft, so they do not send customer emails or consume stock. Historical and already-processed rows remain in the CSV snapshot; they are not recreated by the demo seed workflow.

## Deployed features

- **Order entry:** Open the **Order Entry** tab in the **Field and Form** Lightning app. The `orderCreator` LWC creates a customer order with multiple products and submits it.
- **Screen flow:** Open **Create Order** in the **Sales** app to select a customer, product, and quantity, then create and submit a single-line order. The flow calls the secured, bulk-safe `OrderCreationFlowAction` Apex action.
- **Monitoring:** The **Inventory Dashboard** tab shows low-stock products and grouped order totals. Its Apex reads run in user mode, so results follow the current user’s access. The **Low Stock Products** and **Orders by Status** reports are also available in Reports.
- **Order visibility:** The **Sales Orders** tab is in the Sales app, with **Active Sales Orders** and **All Sales Orders** list views. Customer pages show their Sales Orders; each Sales Order shows its Order Items and linked Products. Product pages also show their Order Items.
- **Price and totals:** Each order line snapshots the product price when it is created. The order total is calculated by the roll-up field.
- **Inventory:** An order is locked and checked against available stock. Global inventory orders deduct `Product__c.Available_Quantity__c`; partner marketplace orders deduct only the selected `Partner_Product__c.Available_Stock__c`. Insufficient stock rejects the order without a deduction, and cancellation restores the same inventory source.
- **Approval rule:** Partner discount codes above 40% wait for Salesforce admin approval before customers can use them. The partner record tracks `Approval_Status__c`; approval or rejection applies to the discount offer, not the customer order. Customer orders are submitted immediately and follow normal stock processing. The `Partner_Discount_Over_40` Approval Process routes discount requests to the designated approver.
- **Permissions:** `Smart_Order_Inventory_Access` grants read/create/edit access to the application records and no delete access.
- **External sync:** Queueable Apex posts processed orders to a Salesforce Named Credential endpoint and records failures. A successful response can create a linked invoice.
- **Assistant actions:** `OrderAssistantLookupAction` provides read-only product stock, pending partner-discount approvals, order detail, and invoice sync lookups. `OrderCreationFlowAction` and the employee Agentforce assistant create global-inventory orders. The storefront creates partner-inventory orders through the marketplace checkout endpoint; it snapshots the chosen offer and seller onto each order item. Discount-code approval remains a partner-side process, so customer orders submit immediately.

## Partner marketplace inventory

Each `Partner_Product__c` record is a seller's offer for one existing `Product__c`, with its own selling price, SKU, active flag, and available stock. The shared catalog product remains the identity across sellers. Storefront visitors can compare active offers, choose a seller for each cart item, and see the chosen seller's price and stock. Live prices and stock are checked again in Salesforce at checkout; the browser does not set order prices.

The marketplace endpoint creates `Sales_Order__c` records with `Inventory_Source__c = Partner_Product_Offers`. Their `Order_Item__c` rows retain the selected offer, partner, and price snapshot. The inventory processor locks and decrements that offer's stock. Global orders created through the employee LWC, Flow, or Agentforce explicitly use `Global_Product_Inventory` and retain existing product-stock behavior. A partner discount code can be used only with that partner's offers, and codes above 40% remain unavailable until that partner's approval completes.

To make live offers available, enable a partner record, then create `Partner_Product__c` offers in **Partner Products** with a positive selling price, nonnegative stock, and active status. The website admin workspace can create or update offers after connecting to Salesforce. No sample offer price or stock is inserted automatically; configure only current, partner-verified values. Assign `Smart_Order_Inventory_Access` to the connected user so the storefront can read offers and write marketplace orders.

After deploying the partner discount approval metadata, run [`scripts/backfill-partner-discount-approvals.apex`](scripts/backfill-partner-discount-approvals.apex) once in the target org. It submits existing discount codes above 40% that have no approval status; those codes remain unavailable until approved.

## Enable external order sync

Sync is **off by default**. Before enabling it:

1. Create a Salesforce Named Credential for the external REST service.
2. Make its base URL accept `POST /orders`. The request includes an `Idempotency-Key` header based on the Salesforce order ID and a JSON body with order, customer name, and line items.
3. Configure the service to honor that idempotency key. It should return a 2xx JSON response containing `externalOrderId` or `orderReference`; optionally include `externalInvoiceId` or `invoiceId` to create an `Invoice__c` record.
4. Set `Order_Sync_Settings__mdt.Default.Enabled` to true and `Named_Credential` to the Named Credential API name.

The included configuration names `OrderSyncMock` as a placeholder but does not create a Named Credential or contact an external service. Until configured and enabled, processed orders remain unsynced and no order data is sent outside Salesforce. Failed HTTP responses are stored in `Sales_Order__c.Sync_Error__c` and do not mark the order as synced.

## Run the storefront

The standalone storefront is in [`website/`](website/). It has a product catalog, seller offer comparison, search, cart, customer checkout, Salesforce OAuth connection, an admin form for products and partner offers, and an admin-key-protected dashboard of recent Salesforce orders and active-order totals. The admin workspace also includes order approvals, live customer and partner directories, partner discount creation, invoice sync status, inventory/reorder insights, and sales totals grouped by order status. The Node server keeps OAuth tokens and secrets off the browser and listens on `127.0.0.1` by default.

1. Install Node.js 20 or newer.
2. From `website`, copy `.env.example` to `.env` and set `SITE_ADMIN_KEY` and `WEBSITE_ID_SECRET` to separate long random values. Set `STORE_CURRENCY` to the Salesforce org currency (the sample defaults to `INR`).
3. The connected org now has a local External Client App named `Smart_Order_Inventory_Website` with API and refresh-token scopes, PKCE required, and a 30-day refresh-token lifetime. For this local development site, its client ID is in `website/.env`. The client secret is optional under this app’s current OAuth policy. For a sandbox, set `SF_LOGIN_URL=https://test.salesforce.com`.
4. Deploy the website external-ID fields and permission-set access from this project. Assign `Smart_Order_Inventory_Access` to the Salesforce user who authorizes the website; the ECA preauthorizes only users with this permission set.
5. Run `npm start` from `website`, then open `http://localhost:4173`. In **Store admin**, enter `SITE_ADMIN_KEY` and choose **Connect Salesforce**.

Customers can register with an email and password, then sign in to see their past orders and Salesforce order status. Passwords are scrypt-hashed and the local account file is encrypted with `WEBSITE_ID_SECRET`; the plaintext password is never stored. If the email already exists in Salesforce, registration also requires the matching full name and phone number on that customer record; records without a phone or with duplicate emails need store-team linking. Customers can continue as guests and check out without signing in. Carrier or delivery tracking is not connected. Store admins can open **Store admin** and load the Salesforce workspace after entering the website admin key. They can create partner discount codes there; codes above 40% remain unavailable until the partner discount approval request is approved.

Until OAuth is configured, the site shows a clearly marked preview from `product-seed.csv`; it cannot submit live orders. After connection, it reads and writes the project's custom `Product__c`, `Customer__c`, `Sales_Order__c`, and `Order_Item__c` objects. The standard Salesforce **Products** page is backed by `Product2`, so this website's custom catalog will not appear there without a separate `Product2` mapping. The Salesforce-to-external order sync described above is a separate feature and remains off until an external endpoint is configured.

The storefront can run locally for demonstration. On checkout, every customer is saved to `Customer__c` and synced to a Salesforce Contact. Business customers also get a Salesforce Account, and the Contact is linked to it. Business Account upserts use a private HMAC-derived external ID to avoid creating duplicates on order retries. Deploy the Account field `Website_Business_ID__c`, the Customer field `Business_Name__c`, and the updated `Smart_Order_Inventory_Access` permission set; grant the connected Salesforce user create/read/edit access to Account and Contact and the listed standard fields. Before exposing the site publicly, host it behind HTTPS, use a production Salesforce callback URL, and keep `.env` private.

## Smart Order AI Assistant

The website assistant uses Gemini through the Node.js server. For product questions, the server retrieves matching live Salesforce catalog data and supplies it to Gemini for a natural-language answer; this avoids Gemini function-call requests, which returned HTTP 503 during testing. Product results fall back to the exact Salesforce answer if Gemini is unavailable. Gemini requests default to `gemini-3.5-flash-lite`, with a 503 fallback to that model. The API key stays on the server. Order tracking remains on the verified customer sign-in flow: the server passes the email from its signed-in customer session to Apex, which restricts results to that customer. Public chat does not accept a customer-provided email or password as proof of identity.

### Support cases

Customers can say “raise a support ticket.” The chat collects a short title, issue details, and optional name/email, shows a summary, and creates the Salesforce Case only after the customer confirms. Cases are created with `Origin=Web` and `Status=New`; the assistant returns the Case record ID. The backend only accepts requests from the configured storefront origin and limits submissions to five per client address per hour. Supplied email is contact information only and is never treated as proof of customer identity or used to look up orders. The API principal needs Case create access plus field access for Subject, Description, Status, Origin, SuppliedName, SuppliedEmail, and SuppliedPhone. The project’s `Smart_Order_Inventory_Access` permission set adds Case create without Case read/edit/delete access; deploy and assign it if the connected principal lacks these rights. Set `WEBSITE_ALLOWED_ORIGINS` to the exact deployed storefront origin before using this endpoint outside local development.

### Configure and deploy

1. In `website/.env`, set `GEMINI_API_KEY`, optionally `GEMINI_MODEL` (default `gemini-3.5-flash-lite`), and `WEBSITE_ALLOWED_ORIGINS` (default `http://localhost:4173`; use exact comma-separated site origins). Keep keys and OAuth credentials on the server; never add them to browser code. The checked-in `.env.example` documents the variables; do not commit `.env`.
2. Configure Salesforce External Client App OAuth and the callback URL in `SF_CALLBACK_URL`. The connected user must have API access and access to the custom objects and queried fields. The Apex lookup uses user-mode queries, so Salesforce object, field, and record access still apply.
3. Deploy `AssistantLookupRestController` and `OrderAssistantLookupAction` with this Salesforce DX project. Ensure `Smart_Order_Inventory_Access` (or an equivalent least-privilege permission set) grants the connected principal the required read access. Verify `/services/apexrest/assistant/lookup` is reachable using that OAuth connection.
4. Set `WEBSITE_ID_SECRET` to a unique random value with at least 32 characters. Customer passwords are scrypt-hashed and the local password-account file is encrypted using this secret. Keep `website/.oauth-secret/` private and backed up with the same secret.
5. Start the website and connect Salesforce from Store admin. New customers can register with a password; existing Salesforce customers must confirm the same name and phone on their customer record during registration. Guests can browse and check out without an account.

The Apex endpoint supports `CHECK_STOCK`, `PENDING_APPROVALS`, `ORDER_DETAILS`, and `INVOICE_STATUS`. The `/api/assistant/query` endpoint remains available as a deterministic Salesforce-only product lookup.

### Agentforce customer assistant

The customer-agent scope is recorded in [`specs/fieldFormStoreAgent.yaml`](specs/fieldFormStoreAgent.yaml): product discovery, storefront guidance, and verified order help. The active Agent Script bundle is [`Field_Form_Store_Agent.agent`](force-app/main/default/aiAuthoringBundles/Field_Form_Store_Agent/Field_Form_Store_Agent.agent). It includes a read-only `AgentforceProductLookupAction` that searches active `Product__c` records using user-mode SOQL and returns current price, stock, and description. The dedicated `Agentforce_Product_Assistant` permission set grants only Product read access and access to that Apex action; it is assigned to the org’s Einstein Agent User.

The `Field_Form_Store_Agent` service agent is active in the connected Developer Edition org (`aforg`, API 68). Its `ESA_Channel` and `ESA_Web_Deployment` remain configured in Salesforce, but the public website no longer loads Salesforce Embedded Messaging: the website assistant is Gemini. The active bundle is a customer-service agent, not an employee agent deployed in the Lightning Agentforce panel. To provide staff with an assistant inside Salesforce, create/configure an Agentforce Employee agent and grant intended staff access; employee agents are the Salesforce type supported in the Lightning Experience panel. The existing service agent remains available for preview and its configured messaging channel. Keep order lookup unavailable to unauthenticated conversations until a trusted Salesforce Messaging identity signal is wired through. See Salesforce’s [Agentforce enablement guide](https://help.salesforce.com/s/articleView?id=ai.copilot_setup_enable.htm&language=en_US&type=5), [Employee agent setup](https://help.salesforce.com/s/articleView?id=ai.agent_employee_agent_setup.htm&language=en_US&type=5), and [Lightning Experience deployment](https://help.salesforce.com/s/articleView?id=ai.agent_deploy_emp_lex.htm&language=en_US&type=5).

### Agentforce employee product lookup

The Version 2 `Field_Form_Support_Assistant_unique_2` bundle is maintained in `force-app/main/default/aiAuthoringBundles/Field_Form_Support_Assistant_unique_2/`. Product, price, stock, and availability questions route to `Order_Inventory_Lookup`; a keyword such as “laptop” is searched before the agent asks a follow-up. Its `Check_Inventory_From_Agent` flow uses a partial product-name match. A live preview verified “Tell me the price of the laptop” returns the Salesforce price, available quantity, and reorder level. The `Store_Operation_Assistant` employee bundle now has a separate confirmed order creation action; deploy the Apex class, GenAI function metadata, employee permission set, and updated agent bundle together, then activate the updated employee agent in the target org.

### Salesforce Enhanced Chat handoff

The connected org still has an Embedded Messaging channel and web deployment bound to the active service agent, with a Salesforce queue as fallback. Embedded Messaging previously created a `MessagingSession` that remained `Waiting` with zero customer or agent messages; the site launcher stayed on `Loading...`. That stalled integration has been removed from the public site in favor of the server-backed Gemini assistant. Do not expose the Gemini key or Salesforce OAuth token to the browser. The storefront's customer sign-in cookie is scoped to that website and must not be treated as Salesforce Messaging identity; pass a trusted, verified customer identity from Salesforce before enabling order lookup in a Messaging channel.

The public storefront is configured to use Gemini rather than Salesforce Embedded Messaging. The former embedded conversation stalled: the session stayed `Waiting` with zero end-user or agent messages, although direct CLI preview of `Field_Form_Store_Agent` returned an answer. Initial Gemini models returned HTTP 503 for tool-enabled requests; a plain request to `gemini-3.5-flash-lite` succeeded. The product flow now retrieves current Salesforce data server-side and asks Gemini to phrase it, with an exact Salesforce answer as fallback. On 2026-11-17, an end-to-end `/api/chat` request returned HTTP 200 and Gemini answered that Laptop (`LAP-001`) costs ₹55,000.00 and has 17 in stock. The storefront chat displayed that same response. The support-ticket flow was tested end to end on 2026-11-17: the storefront created Salesforce Case `00001026` (`TEST: Storefront assistant Case creation check`, Status `New`, Origin `Web`) in org `project1` (`00Dfj00000pFIk1EAG`). This revealed an org mismatch: the website's saved OAuth session points to `wise-raccoon-7zwd3s-dev-ed`, while the intended `aforg` org is `valuehub72-dev-ed` (`00Dfj00000qAATCEA4`), so that Case is not visible in `aforg`. Reconnect the storefront to `aforg` before treating website-created cases as available in the intended org. Salesforce Case describe confirms the connected principal can create Cases and edit the fields used by the form. No additional Salesforce access or security configuration was changed. The internal Field & Form Support Assistant Version 2 is configured for product and inventory lookups.

## Apex tests

- `InventoryProcessingServiceTest` covers price snapshots, immediate order processing regardless of discount size, inventory deduction, stock rejection, partner discount approval, and LWC order creation.
- `OrderSyncQueueableTest` covers a successful mocked response, invoice creation, external failure handling, and sync configuration behavior.
- `OrderInventoryDashboardControllerTest` covers low-stock and grouped order metrics.
- `OrderAssistantLookupActionTest` covers all four assistant lookup types, including pending partner discount approvals.
- `PartnerDiscountApprovalHandlerTest` covers automatic approval routing for partner codes above 40% and immediate eligibility for lower discounts.
- `OrderCreationFlowActionTest` covers bulk order creation and rejection of inactive products.
- `AgentforceProductLookupActionTest` covers product results, blank and unmatched searches, and null input.
- `SampleDataTest` and `ExperienceControllerTest` cover sample-data generation and experience-session lookup.

Before the partner discount approval changes, the latest full Apex run passed 61 of 61 tests and reported 77% org-wide coverage. Full Salesforce source validation passed for 122 components with 58 tests and zero errors; the full 122-component source deployment also succeeded with zero errors. Apex tests for the partner discount approval changes still need to be run against Salesforce after deployment.

## Known implementation gaps

- The `Partner_Discount_Over_40` Approval Process uses the existing hardcoded approver username (`aadityajsf.eaaf3bf2d681@agentforce.com`); replace it with a queue, role, or manager reference for portability.
- The `Check_Product_Inventory` flow is in Draft status and needs activation or removal.
- The `Route_to_ESA` flow contains hardcoded org IDs (serviceChannelId `0N9fj000006GiRRCA0`, queueId `00Gfj00000MxEa9EAF`) that should be parameterized or removed.
- The `fieldAndForm` Experience Cloud network and `ESW_ESA_Web_Deployment_1724800920657` site/embedded messaging deployment remain in metadata but are not used by the public storefront (which now uses the server-backed Gemini assistant).
- The `Partner__c` object stores website partner discount codes. Store admins can create, review, approve, and reject those codes in the website workspace; codes above 40% require approval before use, and product association still controls which items qualify.
- The `Smart_Order_Inventory_Access` permissionset grants Apex class access to `WebsiteCustomerLoginMailer` and several Trailhead/demo classes (CheckWeather, WeatherService, ContextService, Experience*, PersonalizedGuestExperiences, SocialMedia*, LLMService) that appear unrelated to core functionality.
- Verified order lookup in Agentforce is intentionally unavailable until a trusted channel identity is connected. Salesforce CORS is configured for local development only; allowlist the production site’s exact origin when choosing its deployment domain.
- The Create Order screen flow supports one product per order run; the Order Entry LWC supports multiple products. Approval-decision notifications are not configured yet.
- External sync requires a user-provided endpoint and Named Credential before it can run.
- The inventory dashboard is a permission-restricted Lightning page. A public Salesforce Dashboard folder was rejected by automatic access review because it would make the dashboard available across the org.
