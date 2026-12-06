public interface IServiceRequestDispatchStrategy {
    Map<Id, Id> selectTechnicians(List<Service_Request__c> requests);
}