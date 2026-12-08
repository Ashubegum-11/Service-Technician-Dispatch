public class StandardDispatchStrategy extends AbstractServiceRequestDispatchStrategy {
    public override Map<Id, Id> selectTechnicians(
        List<Service_Request__c> requests
    ) {
        Map<Id, Id> selectedTechnicianByRequestId = new Map<Id, Id>();
        Map<Id, List<Technician_Skill__c>> candidatesByRequestId =
            findEligibleTechnicians(requests);
        Set<Id> technicianIds = new Set<Id>();

        for (List<Technician_Skill__c> candidates : candidatesByRequestId.values()) {
            if (candidates == null) {
                continue;
            }

            for (Technician_Skill__c candidate : candidates) {
                if (candidate != null && candidate.Technician__c != null) {
                    technicianIds.add(candidate.Technician__c);
                }
            }
        }

        Map<Id, Integer> openAssignmentCounts =
            TechnicianLoadService.getOpenAssignmentCounts(technicianIds);

        if (requests == null || requests.isEmpty()) {
            return selectedTechnicianByRequestId;
        }

        for (Service_Request__c request : requests) {
            if (request == null || request.Id == null) {
                continue;
            }

            List<Technician_Skill__c> candidates =
                candidatesByRequestId.get(request.Id);
            if (candidates == null || candidates.isEmpty()) {
                continue;
            }

            Set<Id> seenTechnicianIds = new Set<Id>();
            Id selectedTechnicianId;
            Integer lowestAssignmentCount;

            for (Technician_Skill__c candidate : candidates) {
                if (candidate == null || candidate.Technician__c == null) {
                    continue;
                }

                Id technicianId = candidate.Technician__c;
                if (!seenTechnicianIds.add(technicianId)) {
                    continue;
                }

                Integer assignmentCount = openAssignmentCounts.get(technicianId);
                if (assignmentCount == null) {
                    assignmentCount = 0;
                }

                if (lowestAssignmentCount == null || assignmentCount < lowestAssignmentCount) {
                    selectedTechnicianId = technicianId;
                    lowestAssignmentCount = assignmentCount;
                }
            }

            if (selectedTechnicianId != null) {
                selectedTechnicianByRequestId.put(request.Id, selectedTechnicianId);
                // Count this pick as open work so the rest of the batch spreads across technicians.
                openAssignmentCounts.put(selectedTechnicianId, lowestAssignmentCount + 1);
            }
        }

        return selectedTechnicianByRequestId;
    }
}