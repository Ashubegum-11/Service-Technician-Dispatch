# HomeEase Services - Service Technician Dispatch

A Salesforce CRM capstone for **HomeEase Services**, a residential and commercial home-service provider. It takes service requests from customers, dispatches the best-matched technician, tracks work orders, parts, expenses and customer feedback, and reports on operations.

- **Learner:** Ashu Begum (23P61A0516)
- **Source org:** Salesforce Developer Edition `HomeEaseDev` (metadata retrieved with Salesforce CLI)
- **Deployment target:** second free Developer Edition org `HomeEaseDev2` (deployed with all local tests run)
- **Full documentation:** [Document on Service-Technician-Dispatch](https://docs.google.com/document/d/1Ul78ljpdZNCwzG-XsXRuSMJ996XUH0-UlzX8qsbsQdQ/edit?usp=sharing)

## Architecture

```mermaid
flowchart LR
  Customer[Customer] --> SR[Service Request]
  SR --> Trigger[ServiceRequestTrigger]
  Trigger --> Handler[ServiceRequestDispatchHandler]
  Handler --> Selector[DispatchSelector]
  Selector --> Config[Dispatch Custom Metadata]
  Config --> Standard[StandardDispatchStrategy]
  Config --> Urgent[UrgentDispatchStrategy]
  Standard --> Load[TechnicianLoadService]
  Urgent --> Load
  Load --> Assign[Job Assignment]
  Home[Home Page] --> LWC[Technician Availability Dashboard]
  LWC --> Controller[TechAvailabilityController]
  Controller --> Tech[Technician]
```

The dispatch path is bulk-oriented, uses a strategy interface chosen from Custom Metadata, and has a global on/off switch. Class and MVC diagrams are in [docs/diagrams](docs/diagrams).

![Apex class diagram](docs/diagrams/apex-class-diagram.png)

## Data model

Ten custom objects, two standard objects (Account and Contact) and thirteen relationships (5 master-detail, 8 lookups). Customer links to Account for commercial customers and Service Request links to Contact for the person on site. The custom objects are Customer, Service Request, Technician, Skill, Technician Skill (junction), Job Assignment, Work Order, Parts Used, Service Expense and Customer Feedback. Work Order has roll-up summaries (total parts cost, total and approved service expenses), a work-duration formula and a cross-object customer-name formula. Two External ID fields support upsert loads. See [docs/field-dictionary.md](docs/field-dictionary.md) (74 custom fields).

![Entity relationship diagram](docs/diagrams/er-diagram.png)

## Security

- Private OWD on six parent objects; Controlled by Parent on four detail objects; Skill is Public Read Only.
- Role hierarchy: CEO > Service Manager > Dispatcher > Field Technician.
- Permission sets and groups per persona; `Work_Order__c.Labor_Cost__c` and Customer contact fields are hidden from restricted personas.
- Owner-based and criteria-based sharing rules; Customer hierarchy access is off.
- Verified with Login As and `UserRecordAccess` checks (details in the documentation).

## Automation

- Nine active Flows: before-save default priority, urgent-queue routing, status update on assignment, bulk cancellation of assignments, a daily overdue escalation, a scheduled path, an approval-result notification, a guided screen flow and a dispatch-readiness flow.
- Eight validation rules, each honouring the `Bypass_Validation` custom permission.
- A multi-step approval process on Service Expense.
- Apex handles technician selection (strategy pattern), invocable read-only actions and the LWC controller.

> **Note:** `Escalate_Overdue_New_Requests.flow-meta.xml` is the corrected, bulk-safe version (one update after the loop). See the root-cause analysis in the documentation (Epic F.4).

## Lightning Web Components

`technicianAvailabilityDashboard` (parent) and `technicianAvailabilityFilters` (child) show technician availability on the Home page with loading, empty and error states, a refresh action with toast, and a `filterchange` custom event. Data comes from `TechAvailabilityController` (`with sharing`, `WITH USER_MODE`).

## Reports and dashboards

Eight standard reports plus a joined report, two custom report types, a Service Manager dashboard and a Dispatcher dashboard. Catalogue and screenshots are in the documentation (Epic H).

## Screenshots

| Dispatcher dashboard | Service Manager dashboard |
|---|---|
| ![Dispatcher dashboard](evidence/screenshots/dispatcher-dashboard.png) | ![Service Manager dashboard](evidence/screenshots/service-manager-dashboard.png) |

| Technician availability (LWC) | Open service requests |
|---|---|
| ![Technician availability](evidence/screenshots/technician-availability.png) | ![Open service requests](evidence/screenshots/open-service-requests.png) |

| Job assignments by technician | Service expenses by approval status |
|---|---|
| ![Job assignments by technician](evidence/screenshots/job-assignments-by-technician.png) | ![Service expenses by approval status](evidence/screenshots/service-expenses-approval-status.png) |

## Tests

Deployed to `HomeEaseDev2` with `--test-level RunLocalTests`: **45 of 45 tests passed**. A separate full local run (`707bm00001dr5tx`) passed 100% with **88% org-wide coverage**, and every class is at 84% or higher. Tests cover positive, negative, 200-record bulk and `System.runAs` cases. The source org's earlier run was 39 of 39 with 90% coverage; details are in the documentation (Epic D).

## Repository layout

| Path | Content |
|---|---|
| `force-app/main/default` | Apex, trigger, Flows, LWC, objects, security, reports, dashboards |
| `docs/` | Documentation (.docx), field dictionary, diagrams |
| `evidence/` | Report/dashboard screenshots and Data Loader sample CSVs |
| `sfdx-project.json` | Salesforce DX project definition (API 67.0) |

## Deployment verification

The project was retrieved from `HomeEaseDev` with Salesforce CLI, kept in Git, and deployed to a second free Developer Edition org with all local tests run.

| Item | Result |
|---|---|
| Target org | `HomeEaseDev2` (Developer Edition) |
| Date | 7 December 2026 |
| Deploy ID | `0Afbm00000rjcPCCAY` |
| Components | 223 of 223 deployed |
| Tests (`RunLocalTests`) | 45 of 45 passed |
| Org-wide coverage | 88% |

![Second org deployment](evidence/screenshots/second-org-deployment.png)

### Differences from the source org

Deploying to a clean org needed a few changes, because the original snapshot depended on things that only existed in the source org:

- Added the roles (CEO > Service Manager > Dispatcher > Field Technician), the `Service_Request_Queue` queue, the report and dashboard folders, the custom tabs, the custom report types and the Service Expense workflow field updates.
- Added the `HomeEase_Full_Access` permission set and Admin profile access, because deployed fields get no field-level security by default.
- The two approval processes name the target org's user as approver (`23p61a0516.061754807767@agentforce.com`). Change this to a valid user in your own org.
- Removed the Work Order Status filter from the Service Manager dashboard and the first-org usernames from both dashboards.
- Removed the Field Technician home-page override from the app, which pointed to a profile that exists only in the source org.
- `EpicCApprovalProcessTest` now creates its own test user when none exists, and `DispatchReadinessActionTest` no longer calls an invalid `getDescribe()`.

## Deploy and test

```bash
sf org login web --alias HomeEaseDev2
sf project deploy start --source-dir force-app --target-org HomeEaseDev2 --test-level NoTestRun --wait 30
sf org assign permset --name HomeEase_Full_Access --target-org HomeEaseDev2
sf project deploy start --source-dir force-app --target-org HomeEaseDev2 --test-level RunLocalTests --wait 30
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20 --target-org HomeEaseDev2
```

The first deploy creates the objects and the permission set, which is then assigned to your user so the tests can read and write the custom fields.
