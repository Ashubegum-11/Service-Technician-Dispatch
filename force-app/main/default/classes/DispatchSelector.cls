public class DispatchSelector {
    public class DispatchSelectorException extends Exception {}
    private static final String DEFAULT_STRATEGY_CLASS = 'StandardDispatchStrategy';
    @TestVisible
    private static String strategyClassNameOverride;

    public static IServiceRequestDispatchStrategy getStrategy(String priority) {
        if (String.isNotBlank(strategyClassNameOverride)) {
            return instantiateStrategy(strategyClassNameOverride);
        }
        String strategyClassName = DEFAULT_STRATEGY_CLASS;
        if (String.isNotBlank(priority)) {
            Map<String, Dispatch_Config__mdt> configsByName = Dispatch_Config__mdt.getAll();
            for (Dispatch_Config__mdt config : configsByName.values()) {
                if (config.Priority__c == priority && config.Active__c) {
                    strategyClassName = config.Strategy_Class_Name__c;
                    break;
                }
            }
        }
        return instantiateStrategy(strategyClassName);
    }
    @TestVisible
    private static IServiceRequestDispatchStrategy instantiateStrategy(String strategyClassName) {
        if (String.isBlank(strategyClassName)) {
            throw new DispatchSelectorException('The active dispatch configuration does not specify Strategy_Class_Name__c.');
        }
        Type strategyType = Type.forName(strategyClassName);
        if (strategyType == null) {
            throw new DispatchSelectorException('Configured dispatch strategy class "' + strategyClassName + '" was not found.');
        }
        Object strategyInstance;
        try {
            strategyInstance = strategyType.newInstance();
        } catch (Exception e) {
            throw new DispatchSelectorException('Could not instantiate dispatch strategy class "' + strategyClassName + '": ' + e.getMessage());
        }
        if (!(strategyInstance instanceof IServiceRequestDispatchStrategy)) {
            throw new DispatchSelectorException('Configured dispatch strategy class "' + strategyClassName + '" does not implement IServiceRequestDispatchStrategy.');
        }
        return (IServiceRequestDispatchStrategy) strategyInstance;
    }
}