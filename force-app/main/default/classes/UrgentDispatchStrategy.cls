public class UrgentDispatchStrategy extends AbstractServiceRequestDispatchStrategy {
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

            Map<Id, Integer> bestSkillRankByTechnicianId = new Map<Id, Integer>();
            for (Technician_Skill__c candidate : candidates) {
                if (candidate == null || candidate.Technician__c == null) {
                    continue;
                }

                Integer skillRank = getSkillRank(candidate.Skill_Level__c);
                if (skillRank == null) {
                    continue;
                }

                Integer currentBestRank = bestSkillRankByTechnicianId.get(
                    candidate.Technician__c
                );
                if (currentBestRank == null || skillRank > currentBestRank) {
                    bestSkillRankByTechnicianId.put(
                        candidate.Technician__c,
                        skillRank
                    );
                }
            }

            Id selectedTechnicianId;
            Integer highestSkillRank;
            Integer lowestAssignmentCount;

            for (Id technicianId : bestSkillRankByTechnicianId.keySet()) {
                Integer skillRank = bestSkillRankByTechnicianId.get(technicianId);
                Integer assignmentCount = openAssignmentCounts.get(technicianId);
                if (assignmentCount == null) {
                    assignmentCount = 0;
                }

                if (
                    highestSkillRank == null ||
                    skillRank > highestSkillRank ||
                    (skillRank == highestSkillRank && assignmentCount < lowestAssignmentCount)
                ) {
                    selectedTechnicianId = technicianId;
                    highestSkillRank = skillRank;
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

    private static Integer getSkillRank(String skillLevel) {
        if (skillLevel == 'Expert') {
            return 4;
        }
        if (skillLevel == 'Advanced') {
            return 3;
        }
        if (skillLevel == 'Intermediate') {
            return 2;
        }
        if (skillLevel == 'Beginner') {
            return 1;
        }
        return null;
    }
}