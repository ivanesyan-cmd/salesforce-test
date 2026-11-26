# Metadata Drift Monitor — Onboarding Progress Report (Modules 0–2)

**Audience:** PM / stakeholders  
**Environment:** Flosum Stage US (`global-stage-us.flosum.app`)  
**Salesforce orgs:** scratch orgs `mdm-dev` (build) and `mdm-prod` (delivery / connected target)  
**Local project:** `/salesforce_flosum` (SFDX + git)  
**Task source:** [Onboarding Task (Salesforce): Metadata Drift Monitor](https://flosum-dev.atlassian.net/wiki/spaces/~60b66e373aa6050068449294/pages/890273793/Onboarding+Task+Salesforce+Metadata+Drift+Monitor)

---

## 1. Goal of the onboarding task

Build a Salesforce application **Metadata Drift Monitor** that:

1. Lets an administrator connect one or more Salesforce orgs.
2. Loads metadata types and lets the admin choose which types to track.
3. Scans those types on a schedule, detects Added / Modified / Deleted components.
4. Notifies the responsible user and shows results in the UI.
5. Is developed in **dev**, delivered to **prod** through **Flosum DevOps**.

Deliverables: an **SFDX project in git** and a **working app in the organization**.

This report covers everything completed so far: environment setup, **Module 0**, **Module 1**, **Module 2**, and the start of SoapUI practice.

---

## 2. High-level outcome so far

| Area | Status | What we gained |
|------|--------|----------------|
| SFDX project + git | Done | Versioned source of truth for Flosum delivery |
| Two scratch orgs (`mdm-dev`, `mdm-prod`) | Done | Real dev → prod practice path |
| Flosum Stage US org connections | Done | Orgs visible to DevOps for later retrieve/deploy |
| Module 0 — Application skeleton | Done | App, roles, admin Custom Permission |
| Module 1 — Org connection | Done | OAuth Client Credentials, connect UI, saved credentials |
| Module 2 — Metadata API client | Done | Hand-built SOAP `describeMetadata` / `listMetadata` |
| SoapUI practice | Started | Manual inspection of Metadata API XML/Faults |

---

## 3. Step-by-step actions (with purpose)

### Phase A — Project foundation

#### A1. Create SFDX project

**Actions / commands**

```bash
cd ~/Desktop/salesforce_flosum
sf project generate --name .
git init
git add .
git commit -m "chore: init SFDX project for Metadata Drift Monitor"
sf --version
```

**Why**  
The task requires an SFDX project in git. This is the folder structure Flosum and Salesforce CLI expect (`force-app/`, `sfdx-project.json`, etc.).

**What it gave us**  
A local place to store Apex, LWC, objects, permission sets, and commit history for delivery.

---

#### A2. Create two scratch orgs (dev + prod)

**Actions / commands**

```bash
sf org create scratch \
  --definition-file config/project-scratch-def.json \
  --alias mdm-dev \
  --duration-days 30 \
  --set-default

sf org create scratch \
  --definition-file config/project-scratch-def.json \
  --alias mdm-prod \
  --duration-days 30

sf org list
```

(Earlier unused scratch orgs were deleted to start clean.)

**Why**  
The task asks for two orgs: build in **dev**, deliver to **prod** through Flosum. Scratch orgs are preferred over Developer Edition because of higher limits.

**What it gave us**

| Alias | Role |
|-------|------|
| `mdm-dev` | Development org (default) |
| `mdm-prod` | Target org + “connected org” used when testing Module 1/2 |

---

#### A3. Connect both orgs to Flosum Stage US

**Actions**

1. Generate passwords for web login:

```bash
sf org generate password --target-org mdm-dev
sf org generate password --target-org mdm-prod
sf org display user --target-org mdm-dev
sf org display user --target-org mdm-prod
```

2. In each Salesforce org, create an **External Client App** (OAuth).
3. In Flosum (`global-stage-us.flosum.app`) → Global Settings → **Create organization**:
   - Name, Organization Type = **Sandbox**, Environment = Dev/Prod
   - Client ID / Client Secret from the External Client App
   - Topology (existing or new)
4. Complete Salesforce login / Allow.
5. Assign the **DevOps** app to both organizations.

**Why**  
Flosum cannot retrieve or deploy metadata until orgs are registered in the tenant and DevOps is assigned. Stage US uses Client ID/Secret (External Client App), not only a simple username login.

**What it gave us**  
Both scratch orgs connected in Flosum Stage US, ready for later branch/retrieve/deploy practice.

**Note encountered**  
`invalid_client_id` on the second org was fixed by creating a **separate** External Client App in `mdm-prod` (not reusing the `mdm-dev` key) and waiting for OAuth settings to propagate; Client Credentials **Run As** user = `test-gi1yyroo2hmh@example.com`.

---

### Phase B — Module 0: Application skeleton

#### B1. Custom Permission

**Actions (Setup UI in `mdm-dev`)**

- Setup → Custom Permissions → **New**
- Label: `Metadata Monitor Admin`
- API Name: `Metadata_Monitor_Admin`

**Why**  
One shared “admin capability” checked in LWC (`@salesforce/customPermission/...`) and in Apex (`FeatureManagement.checkPermission(...)`). Hiding a button in the UI is not enough, because `@AuraEnabled` methods can be called directly.

**What it gave us**  
A secure gate for administrator-only actions in later modules.

---

#### B2. Permission Sets

**Actions**

1. Permission Set **Metadata Monitor Administrator**
   - Includes Custom Permission `Metadata_Monitor_Admin`
2. Permission Set **Metadata Monitor Viewer**
   - No admin Custom Permission (view only)
3. Assign Administrator set to the working user:

```bash
sf org assign permset --name Metadata_Monitor_Administrator --target-org mdm-dev
```

**Why**  
The app has two roles: Administrator (configure) and Viewer (read-only).

**What it gave us**  
Role separation that later modules extend with object/field/tab access.

---

#### B3. Lightning App “Metadata Monitor”

**Actions**

- App Manager → New Lightning App → `Metadata Monitor` / `Metadata_Monitor`
- Assign app visibility via Permission Sets (**Assigned Apps**)
- Later: add **Organizations** tab to Navigation Items

**Why**  
Single App Launcher entry point for the product.

**What it gave us**  
App visible in App Launcher for users with the Permission Sets.

---

#### B4. Retrieve Module 0 into git

**Actions / commands**

```bash
sf project retrieve start \
  --metadata CustomPermission:Metadata_Monitor_Admin \
  --metadata PermissionSet:Metadata_Monitor_Administrator \
  --metadata PermissionSet:Metadata_Monitor_Viewer \
  --metadata CustomApplication:Metadata_Monitor \
  --target-org mdm-dev

git add force-app
git commit -m "feat: module 0 application skeleton"
```

**Why**  
Anything that exists only in the org cannot be delivered to prod through Flosum/git.

**What it gave us**  
Module 0 metadata in source control.

---

### Phase C — Module 1: Org connection

#### C1. Data model — `Organization__c`

**Actions (Setup → Object Manager)**

Custom object **Organization** with fields:

| Field | Type | Purpose |
|-------|------|---------|
| Name | Text | Display name (“Prod”, “UAT”) |
| `Organization_Id__c` | Text(18), External Id, Unique | Salesforce Org Id from OAuth `id` URL |
| `Responsible_User__c` | Lookup(User) | Receives change summaries (Module 6) |

Also created **Organizations** tab and added it to the Metadata Monitor app.

**Why**  
This object represents a connected Salesforce org inside our app.

**What it gave us**  
A place to store connected orgs and the responsible user.

**Note encountered**  
Field was first created as `Organization_Id_c__c` because `__c` was typed into Field Name. Fixed by recreating with Field Name = `Organization_Id` (Salesforce adds `__c`).

---

#### C2. Credentials — List Custom Setting `Organization_Credential__c`

**Actions**

- Custom Settings → New → Type **List**, Visibility **Protected**
- Fields: `My_Domain_Url__c`, `Client_Id__c`, `Client_Secret__c`, `Access_Token__c`
- Name of each setting row = Organization Id

**Why**  
Secrets and tokens must not be exposed through normal object UI/tabs. Only Apex reads/writes them. No Permission Set access is granted to this setting.

**What it gave us**  
Secure storage for Client Credentials and access tokens.

---

#### C3. Object permissions

**Actions**

| | Administrator | Viewer |
|--|---------------|--------|
| Organization__c | CRUD + tab visible | Read + tab visible |
| Organization_Credential__c | None | None |
| Custom Permission Admin | Yes | No |

**Why**  
Viewers can see orgs; only admins can connect/change credentials; credentials never appear in the UI layer.

**What it gave us**  
Correct security baseline for Module 1.

---

#### C4. Apex — OAuth Client Credentials

**Files created / deployed**

- `OrganizationAuthService` — request token, map errors, never log secrets
- `OrganizationConnectionService` — test/save connection (callouts first, then DML)
- `OrganizationConnectionController` — `@AuraEnabled` entry points
- `OrganizationConnectionRequest` — DTO for LWC → Apex

**Deploy command**

```bash
sf project deploy start --source-dir force-app/main/default/classes --target-org mdm-dev
```

**Why**  
Module 1 must obtain a token with Client Credentials Flow, store it, refresh only on `INVALID_SESSION_ID`, and show clear errors (`Unauthorized endpoint`, `invalid_client` / `invalid_grant`).

**What it gave us**  
Server-side connection logic reusable by UI and later Metadata API calls.

---

#### C5. UI — Connect form + New override + Edit credentials

**Files**

- LWC `organizationConnectionForm` (Name, My Domain URL, Client Id, Client Secret, Responsible User, Test, Save)
- Aura `organizationNewOverride` (required wrapper: LWC cannot override a standard button directly)

**Setup actions**

1. Apex Class Access on Administrator Permission Set
2. Override **New** on Organization → `organizationNewOverride`
3. Quick Action **Edit credentials** (LWC)
4. Lightning Record Page for Organization + Dynamic Action + Org Default activation
5. Remote Site Setting for the connected org My Domain URL

**Why**  
Administrators connect orgs through a custom form; secrets are password fields and never displayed again.

**What it gave us**  
Working connect UX in the Metadata Monitor app.

**Bugs fixed during implementation**

1. LWC was not reading input values correctly → switched to reading field values at submit time (`data-field` + `input.value`).
2. Apex DTO deserialization → introduced top-level `OrganizationConnectionRequest`.

---

#### C6. End-to-end connection test

**Actions**

1. In `mdm-prod`: External Client App with **Client Credentials Flow** + Run As admin.
2. In `mdm-dev`: Remote Site for prod My Domain.
3. In Metadata Monitor → Organizations → New → fill form → **Test connection** → **Save**.

**Result**

- Success toast: Connection successful  
- Org Id: `00DO500000veRwjMAE` (matches `mdm-prod`)  
- Organization record created; credentials stored in Custom Setting  

**Why**  
Proves Module 1 “Done when”: org connected, Org Id filled, token saved, clear errors when misconfigured.

**What it gave us**  
A live connected org usable by Module 2+.

---

#### C7. Retrieve Module 1 into git

**Actions / commands**

```bash
sf project retrieve start \
  --metadata CustomObject:Organization__c \
  --metadata CustomObject:Organization_Credential__c \
  --metadata CustomTab:Organization__c \
  --metadata ApexClass:OrganizationAuthService \
  --metadata ApexClass:OrganizationConnectionService \
  --metadata ApexClass:OrganizationConnectionController \
  --metadata ApexClass:OrganizationConnectionRequest \
  --metadata LightningComponentBundle:organizationConnectionForm \
  --metadata AuraDefinitionBundle:organizationNewOverride \
  --metadata FlexiPage:Organization_Record_Page \
  --metadata PermissionSet:Metadata_Monitor_Administrator \
  --metadata PermissionSet:Metadata_Monitor_Viewer \
  --metadata CustomApplication:Metadata_Monitor \
  # (+ layout, quick action, remote site as needed)
  --target-org mdm-dev

git add force-app
git commit -m "feat: module 1 org connection with OAuth client credentials"
```

**Why**  
Persist Module 1 metadata for Flosum/git delivery. Org **data** (records, tokens) is intentionally not committed.

**What it gave us**  
Commit history covering Modules 0–1 under author `ivanesyan-cmd <ivanesyan@flosum.com>`.

**Note**  
Local git remote `origin` was not configured at first (`git push origin master` failed). Commit exists locally; remote can be added when the team repo URL is ready. Flosum can also hold branches independently of GitHub.

---

### Phase D — Module 2: Metadata API client

#### D1. Implement SOAP client (no apex-mdapi)

**Files created / deployed**

| Class | Purpose |
|-------|---------|
| `MetadataTypeInfo` | DTO for describeMetadata (`xmlName`, `childXmlNames`, `inFolder`, `suffix`) |
| `MetadataComponentInfo` | DTO for listMetadata component fields |
| `MetadataApiException` | SOAP Fault (`faultCode`, `faultString`) |
| `MetadataApiClient` | Builds SOAP, callout to `/services/Soap/m/{version}`, parses XML with `Dom.Document`, token refresh on `INVALID_SESSION_ID` |

**Deploy**

```bash
sf project deploy start \
  --source-dir force-app/main/default/classes/MetadataTypeInfo.cls \
  --source-dir force-app/main/default/classes/MetadataTypeInfo.cls-meta.xml \
  --source-dir force-app/main/default/classes/MetadataComponentInfo.cls \
  --source-dir force-app/main/default/classes/MetadataComponentInfo.cls-meta.xml \
  --source-dir force-app/main/default/classes/MetadataApiException.cls \
  --source-dir force-app/main/default/classes/MetadataApiException.cls-meta.xml \
  --source-dir force-app/main/default/classes/MetadataApiClient.cls \
  --source-dir force-app/main/default/classes/MetadataApiClient.cls-meta.xml \
  --target-org mdm-dev
```

**Why**  
The task forbids `MetadataService` from apex-mdapi. The point is to work with Metadata API SOAP/XML by hand. Modules 3–4 will call this client.

**What it gave us**  
Reusable Metadata API access using the token stored in Module 1.

---

#### D2. Verify with Anonymous Apex

**Command**

```bash
sf apex run --target-org mdm-dev
```

**Script (summary)**

```apex
String orgId = '00DO500000veRwjMAE';
List<MetadataTypeInfo> types = MetadataApiClient.describeMetadata(orgId);
List<MetadataComponentInfo> classes = MetadataApiClient.listMetadata(orgId, 'ApexClass');
try {
    MetadataApiClient.listMetadata(orgId, 'TypeThatDoesNotExistZZZ');
} catch (MetadataApiException e) {
    System.debug(e.faultCode + ' ' + e.faultString);
}
```

**Results**

| Check | Result |
|-------|--------|
| `describeMetadata` | `types=207`; CustomObject children parsed correctly |
| `listMetadata(ApexClass)` | `count=0` (empty scratch — expected) |
| Unknown type | `faultCode=sf:INVALID_TYPE`, clear fault string |

**Why**  
Module 2 “Done when”: both requests work from Anonymous Apex; bad type returns a clear error.

**What it gave us**  
Confirmed Module 2 acceptance criteria.

---

### Phase E — SoapUI practice (supporting Module 2)

SoapUI is **not a separate numbered module**. It is the recommended hands-on practice from section 4 of the task (“Metadata API by hand in SoapUI”).

#### E1. Generate Metadata WSDL

**Actions**

```bash
sf org open --target-org mdm-prod
```

- Setup → API → **Generate Metadata WSDL** → save file

**Why**  
SoapUI builds a SOAP project from the WSDL so `describeMetadata` / `listMetadata` appear as operations.

#### E2. Create SoapUI project + auth

**Actions**

- New SOAP Project from the WSDL  
- Use instance URL only: `https://<scratch>.scratch.my.salesforce.com`  
- Endpoint pattern: `{instance_url}/services/Soap/m/68.0`  
- Session from browser `sid` cookie or CLI access token in `SessionHeader`

#### E3. Run `describeMetadata` in SoapUI

**Actions**

- Set endpoint, headers (`Content-Type: text/xml; charset=UTF-8`, `SOAPAction: ""`)
- Paste SOAP envelope with `SessionHeader` + `asOfVersion`
- Execute and inspect `metadataObjects` in the response

**Why**  
See real XML / SOAP Faults before relying only on Apex parsing. Helps debug Module 2 and later modules.

**Status**  
Started; `describeMetadata` request prepared/run. Next optional steps: `listMetadata` for `ApexClass` / `CustomField`, and Fault cases (`INVALID_SESSION_ID`, unknown type).

---

## 4. Commands cheat sheet (most used)

```bash
# Orgs
sf org list
sf org open --target-org mdm-dev
sf org open --target-org mdm-prod
sf org display user --target-org mdm-dev
sf org generate password --target-org mdm-dev

# Deploy / retrieve
sf project deploy start --source-dir force-app/main/default/classes --target-org mdm-dev
sf project retrieve start --metadata <Type:Name> --target-org mdm-dev

# Apex test
sf apex run --target-org mdm-dev

# Git
git status
git add force-app
git commit -m "feat: ..."
git log
```

---

## 5. Git commits so far

| Commit message | Scope |
|----------------|--------|
| `chore: init SFDX project for Metadata Drift Monitor` | Project scaffold |
| `feat: module 0 application skeleton` | App, permission sets, custom permission |
| `feat: module 1 org connection with OAuth client credentials` | Objects, Apex, LWC/Aura, record page, remote site |

Author used for commits: `ivanesyan-cmd <ivanesyan@flosum.com>` (no Cursor co-author trailer).

---

## 6. What remains (next modules)

| # | Module | Depends on | Result |
|---|--------|------------|--------|
| 3 | Metadata types | 2 | Load types, dual-listbox tracked selection |
| 4 | Scanning | 3 | Batch detects Added / Modified / Deleted |
| 5 | Schedule | 4 | Hourly scan for active orgs |
| 6 | Notifications | 4 | Flow + Custom Notification to responsible user |
| 7 | Component views | 4 | Related lists / list views |
| — | Flosum delivery | ongoing | Deploy finished modules from `mdm-dev` to `mdm-prod` via Flosum |

Also recommended later: unit tests with `HttpCalloutMock` (75%+ coverage per module), and finishing SoapUI `listMetadata` exercises.

---

## 7. Summary for PM

In this onboarding slice we stood up the full **local + Salesforce + Flosum Stage** foundation, then completed the first three product building blocks:

1. **Module 0** — app shell and admin/viewer permissions  
2. **Module 1** — connect external Salesforce orgs with OAuth Client Credentials and a custom UI  
3. **Module 2** — call Salesforce Metadata API over SOAP from Apex, with verified Anonymous Apex results  

This unblocks **Module 3 (tracked metadata types)** and keeps the work aligned with Flosum DevOps delivery practice (dev org → git/Flosum → prod org).
