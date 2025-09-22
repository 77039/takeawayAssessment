public class PartProductSyncUtil {
    public class AuthorizationException extends Exception {}

    
    public static Boolean isUserAuthorized() {
        // Profile name check (relies on profile label 'System Administrator')
        try {
            Profile p = [SELECT Name FROM Profile WHERE Id = :UserInfo.getProfileId() LIMIT 1];
            if (p != null && p.Name == 'System Administrator') {
                return true;
            }
        } catch (Exception e) {
            // continue to permset check
        }

        // Permission set check
        List<PermissionSet> psets = [SELECT Id FROM PermissionSet WHERE Name = 'CQ_Product_Admin' LIMIT 1];
        if (psets.isEmpty()) return false;
        List<PermissionSetAssignment> psa = [
            SELECT Id FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :psets[0].Id
            LIMIT 1
        ];
        return (psa != null && psa.size() > 0);
    }
}