global class BenefitsVerificationInterImpl
    implements healthcloudext.IBenefitsVerificationInterOp {

    public List<healthcloudext.BenefitsVerificationResponse> verifyBenefits(
        List<healthcloudext.BenefitsVerificationRequest> requests
    ) {
        List<healthcloudext.BenefitsVerificationResponse> responses =
            new List<healthcloudext.BenefitsVerificationResponse>();

        Integer counter = 1;

        for (healthcloudext.BenefitsVerificationRequest req : requests) {

            healthcloudext.BenefitsVerificationResponse response =
                new healthcloudext.BenefitsVerificationResponse();

            // Try to preserve the incoming request identifier without
            // depending on undocumented request properties at compile time.
            String requestId;

            try {
                Map<String, Object> requestMap =
                    (Map<String, Object>) JSON.deserializeUntyped(
                        JSON.serialize(req)
                    );

                if (requestMap.containsKey('benefitsRequestId')) {
                    requestId =
                        String.valueOf(requestMap.get('benefitsRequestId'));
                } else if (requestMap.containsKey('requestId')) {
                    requestId =
                        String.valueOf(requestMap.get('requestId'));
                }
            } catch (Exception e) {
                // For a POC, fall back to a generated correlation id.
            }

            if (String.isBlank(requestId)) {
                requestId =
                    'POC-BEN-' +
                    String.valueOf(System.currentTimeMillis()) +
                    '-' +
                    String.valueOf(counter);
            }

            response.benefitsRequestId = requestId;

            // John Smith POC Member Plan
            response.memberNumber = 'SMH-100001';
            response.groupNumber = 'SMH-GRP-001';

            // Coverage
            response.isCoverageActive = true;
            response.benefitPeriodStartDate = '2026-01-01';
            response.benefitPeriodEndDate = '2026-12-31';

            // No integration error
            response.errorResponse = null;

            // Benefit/service
            healthcloudext.BenefitsItem personalCare =
                new healthcloudext.BenefitsItem();

            personalCare.benefitsCategory = 'Home Health';
            personalCare.serviceType = 'Personal Care';
            personalCare.serviceTypeCode = 'POC-PERSONAL-CARE';
            personalCare.inPlanNetworkIndicator = true;
            personalCare.notes =
                'Home Health Personal Care is covered under the member plan.';

            personalCare.benefitsItemLimit =
                new List<healthcloudext.BenefitsItemLimit>();

            response.benefitsItem =
                new List<healthcloudext.BenefitsItem>{
                    personalCare
                };

            response.jsonResponse = JSON.serialize(
                new Map<String, Object>{
                    'memberNumber' => 'SMH-100001',
                    'groupNumber' => 'SMH-GRP-001',
                    'coverageActive' => true,
                    'service' => 'Personal Care',
                    'serviceCode' => 'POC-PERSONAL-CARE',
                    'category' => 'Home Health',
                    'message' => 'Mock POC benefits verification successful'
                }
            );

            responses.add(response);
            counter++;
        }

        return responses;
    }
}