// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_error.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ApiError _$ApiErrorFromJson(Map<String, dynamic> json) => ApiError(
  code: $enumDecode(_$ApiErrorCodeEnumMap, json['code']),
  message: json['message'] as String,
  issues: (json['issues'] as List<dynamic>?)
      ?.map((e) => WorkflowIssue.fromJson(e as Map<String, dynamic>))
      .toList(),
  hint: json['hint'] as String?,
  details: json['details'] as Map<String, dynamic>?,
);

Map<String, dynamic> _$ApiErrorToJson(ApiError instance) => <String, dynamic>{
  'code': _$ApiErrorCodeEnumMap[instance.code]!,
  'message': instance.message,
  'issues': ?instance.issues?.map((e) => e.toJson()).toList(),
  'hint': ?instance.hint,
  'details': ?instance.details,
};

const _$ApiErrorCodeEnumMap = {
  ApiErrorCode.invalidRequest: 'invalid_request',
  ApiErrorCode.unauthorized: 'unauthorized',
  ApiErrorCode.forbidden: 'forbidden',
  ApiErrorCode.csrf: 'csrf',
  ApiErrorCode.notFound: 'not_found',
  ApiErrorCode.methodNotAllowed: 'method_not_allowed',
  ApiErrorCode.conflict: 'conflict',
  ApiErrorCode.credentialInUse: 'credential_in_use',
  ApiErrorCode.alreadyDecided: 'already_decided',
  ApiErrorCode.resyncRequired: 'resync_required',
  ApiErrorCode.credentialRejected: 'credential_rejected',
  ApiErrorCode.workflowInvalid: 'workflow_invalid',
  ApiErrorCode.sshUrlRequired: 'ssh_url_required',
  ApiErrorCode.payloadTooLarge: 'payload_too_large',
  ApiErrorCode.upgradeRequired: 'upgrade_required',
  ApiErrorCode.rateLimited: 'rate_limited',
  ApiErrorCode.internal: 'internal',
  ApiErrorCode.upstreamError: 'upstream_error',
  ApiErrorCode.secretsLocked: 'secrets_locked',
};

ErrorResponse _$ErrorResponseFromJson(Map<String, dynamic> json) =>
    ErrorResponse(ApiError.fromJson(json['error'] as Map<String, dynamic>));

Map<String, dynamic> _$ErrorResponseToJson(ErrorResponse instance) =>
    <String, dynamic>{'error': instance.error.toJson()};
