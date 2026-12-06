public with sharing class DispatchReadinessAction {
    public class ReadinessRequest {
        @InvocableVariable(label='Service Request ID' description='ID of the existing Service Request to assess.' required=true)
        public Id serviceRequestId;
    }

    public class ReadinessResult {
        @InvocableVariable(label='Service Request ID' description='Service Request assessed by this result.')
        public Id serviceRequestId;
        @InvocableVariable(label='Ready for Dispatch' description='True only when the request passes the read-only dispatch readiness checks.')
        public Boolean readyForDispatch;
        @InvocableVariable(label='Reason Code' description='Machine-readable result explaining the readiness decision.')
        public String reasonCode;
        @InvocableVariable(label='Message' description='Human-readable explanation of the readiness decision.')
        public String message;
    }

    @InvocableMethod(
        label='Check Service Request Dispatch Readiness'
        description='Read-only check of dispatch enablement, request status, dispatch strategy, eligible technician skills, and existing assignments. This action never creates or updates records.'
    )
    public static List<ReadinessResult> checkReadiness(List<ReadinessRequest> requests) {
        List<ReadinessResult> results = new List<ReadinessResult>();
        if (requests == null || requests.isEmpty()) {
            return results;
        }

        Set<Id> requestIds = new Set<Id>();
        for (ReadinessRequest requestInput : requests) {
            if (requestInput != null && requestInput.serviceRequestId != null) {
                requestIds.add(requestInput.serviceRequestId);
            }
        }

        Map<Id, Service_Request__c> requestsById = new Map<Id, Service_Request__c>();
        Set<Id> requestIdsWithAssignments = new Set<Id>();
        if (!requestIds.isEmpty()) {
            requestsById = new Map<Id, Service_Request__c>([
                SELECT Id, Request_Status__c, Priority__c, Service_Category__c
                FROM Service_Request__c
                WHERE Id IN :requestIds
            ]);
            for (Job_Assignment__c assignment : [
                SELECT Service_Request__c
                FROM Job_Assignment__c
                WHERE Service_Request__c IN :requestIds
            ]) {
                requestIdsWithAssignments.add(assignment.Service_Request__c);
            }
        }

        Dispatch_Control__mdt dispatchControl =
            Dispatch_Control__mdt.getInstance('Global_Dispatch_Control');
        Boolean dispatchEnabled = dispatchControl != null && dispatchControl.Dispatch_Enabled__c;

        Map<String, String> strategyKindByPriority = new Map<String, String>();
        Map<Id, String> strategyKindByRequestId = new Map<Id, String>();
        Set<String> categoriesToCheck = new Set<String>();

        for (Id requestId : requestIds) {
            Service_Request__c requestRecord = requestsById.get(requestId);
            if (requestRecord == null || requestRecord.Request_Status__c != 'New' ||
                String.isBlank(requestRecord.Service_Category__c) ||
                requestIdsWithAssignments.contains(requestId) || !dispatchEnabled) {
                continue;
            }

            String priorityKey = String.isBlank(requestRecord.Priority__c)
                ? ''
                : requestRecord.Priority__c;
            if (!strategyKindByPriority.containsKey(priorityKey)) {
                strategyKindByPriority.put(priorityKey, resolveStrategyKind(priorityKey));
            }
            String strategyKind = strategyKindByPriority.get(priorityKey);
            strategyKindByRequestId.put(requestId, strategyKind);
            if (strategyKind == 'STANDARD' || strategyKind == 'URGENT') {
                categoriesToCheck.add(requestRecord.Service_Category__c);
            }
        }

        Set<String> standardEligibleCategories = new Set<String>();
        Set<String> urgentEligibleCategories = new Set<String>();
        if (!categoriesToCheck.isEmpty()) {
            for (Technician_Skill__c technicianSkill : [
                SELECT Skill__r.Name, Skill_Level__c
                FROM Technician_Skill__c
                WHERE Skill__r.Active__c = true
                    AND Skill__r.Name IN :categoriesToCheck
                    AND Technician__r.Availability_Status__c = 'Available'
            ]) {
                String categoryKey = normalize(technicianSkill.Skill__r.Name);
                standardEligibleCategories.add(categoryKey);
                if (isSupportedUrgentSkillLevel(technicianSkill.Skill_Level__c)) {
                    urgentEligibleCategories.add(categoryKey);
                }
            }
        }

        for (ReadinessRequest requestInput : requests) {
            ReadinessResult result = new ReadinessResult();
            if (requestInput == null || requestInput.serviceRequestId == null) {
                result.readyForDispatch = false;
                result.reasonCode = 'INVALID_INPUT';
                result.message = 'Provide a Service Request ID to check dispatch readiness.';
                results.add(result);
                continue;
            }

            result.serviceRequestId = requestInput.serviceRequestId;
            Service_Request__c requestRecord = requestsById.get(requestInput.serviceRequestId);
            if (requestRecord == null) {
                setNotReady(result, 'REQUEST_NOT_FOUND', 'The supplied ID does not identify an accessible Service Request.');
            } else if (requestIdsWithAssignments.contains(requestRecord.Id)) {
                setNotReady(result, 'ASSIGNMENT_EXISTS', 'A Job Assignment already exists for this Service Request; no duplicate dispatch is recommended.');
            } else if (!dispatchEnabled) {
                setNotReady(result, 'DISPATCH_DISABLED', 'Global dispatch is missing or disabled in Dispatch_Control metadata.');
            } else if (requestRecord.Request_Status__c != 'New') {
                setNotReady(result, 'STATUS_NOT_NEW', 'Only Service Requests with New status are eligible for dispatch.');
            } else if (String.isBlank(requestRecord.Service_Category__c)) {
                setNotReady(result, 'CATEGORY_MISSING', 'A Service Category is required to find an eligible technician.');
            } else {
                String priorityKey = String.isBlank(requestRecord.Priority__c)
                    ? ''
                    : requestRecord.Priority__c;
                String strategyKind = strategyKindByRequestId.get(requestRecord.Id);
                if (strategyKind == 'INVALID') {
                    setNotReady(result, 'STRATEGY_CONFIGURATION_INVALID', 'The dispatch strategy configured for this priority could not be resolved.');
                } else if (strategyKind == 'UNSUPPORTED') {
                    setNotReady(result, 'STRATEGY_NOT_SUPPORTED', 'The configured strategy is valid but this readiness check cannot safely evaluate its technician-selection rules.');
                } else {
                    String categoryKey = normalize(requestRecord.Service_Category__c);
                    Boolean hasEligibleTechnician = strategyKind == 'URGENT'
                        ? urgentEligibleCategories.contains(categoryKey)
                        : standardEligibleCategories.contains(categoryKey);
                    if (hasEligibleTechnician) {
                        result.readyForDispatch = true;
                        result.reasonCode = 'READY';
                        result.message = 'Dispatch is enabled, the request is New, no assignment exists, and an available technician has the required active skill.';
                    } else {
                        setNotReady(result, 'NO_ELIGIBLE_TECHNICIAN', 'No available technician with an active matching skill was found for this dispatch strategy.');
                    }
                }
            }
            results.add(result);
        }
        return results;
    }

    private static String resolveStrategyKind(String priority) {
        try {
            IServiceRequestDispatchStrategy strategy = DispatchSelector.getStrategy(priority);
            if (strategy instanceof StandardDispatchStrategy) {
                return 'STANDARD';
            }
            if (strategy instanceof UrgentDispatchStrategy) {
                return 'URGENT';
            }
            return 'UNSUPPORTED';
        } catch (Exception ex) {
            return 'INVALID';
        }
    }

    private static Boolean isSupportedUrgentSkillLevel(String skillLevel) {
        return skillLevel == 'Expert' || skillLevel == 'Advanced' ||
            skillLevel == 'Intermediate' || skillLevel == 'Beginner';
    }

    private static String normalize(String value) {
        return String.isBlank(value) ? '' : value.trim().toLowerCase();
    }

    private static void setNotReady(ReadinessResult result, String reasonCode, String message) {
        result.readyForDispatch = false;
        result.reasonCode = reasonCode;
        result.message = message;
    }
}
