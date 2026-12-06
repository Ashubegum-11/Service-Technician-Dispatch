# HomeEase Services - Service Technician Dispatch

A Salesforce CRM capstone for **HomeEase Services**, a residential and commercial home-service provider. It takes service requests from customers, dispatches the best-matched technician, tracks work orders, parts, expenses and customer feedback, and reports on operations.

- **Learner:** Ashu Begum (23P61A0516)
- - **Source org:** Salesforce Developer Edition `HomeEaseDev`
- **Deployment target:** second Developer Edition org `HomeEaseDev2`
- **Full documentation:** [docs/HomeEase_Services_Project_Implementation_Documentation.docx](docs/HomeEase_Services_Project_Implementation_Documentation.docx)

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

## Data model

Ten custom objects and eleven relationships: Customer, Service Request, Technician, Skill, Technician Skill (junction), Job Assignment, Work Order, Parts Used, Service Expense and Customer Feedback. Work Order has roll-up summaries (total parts cost, total and approved service expenses), a work-duration formula and a cross-object customer-name formula. Two External ID fields support upsert loads. See [docs/field-dictionary.md](docs/field-dictionary.md) (74 custom fields).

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

## Tests

Latest full `RunLocalTests` run `707gL00001iOcp3`: **39 of 39 passed, 90% org-wide coverage**, every class at or above 85.2%. Tests cover positive, negative, 200-record bulk and `System.runAs` cases. Details are in the documentation (Epic D).

## Repository layout

| Path | Content |
|---|---|
| `force-app/main/default` | Apex, trigger, Flows, LWC, objects, security, reports, dashboards |
| `docs/` | Documentation (.docx), field dictionary, diagrams |
| `evidence/` | Report/dashboard screenshots and Data Loader sample CSVs |
| `sfdx-project.json` | Salesforce DX project definition (API 67.0) |

## Deploy and test

```bash
sf org login web --alias HomeEaseDev
sf project deploy start --source-dir force-app --target-org HomeEaseDev
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20 --target-org HomeEaseDev
```

Review the deployment first: the source is a snapshot of org metadata, and the note above about the overdue Flow applies.
