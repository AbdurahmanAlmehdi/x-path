import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:xp_api/xp_api.dart';
import 'package:xp_engine/xp_engine.dart';
import 'package:xpd/src/api/allowed_origins.dart';
import 'package:xpd/src/api/api_handler.dart';
import 'package:xpd/src/api/api_router.dart';
import 'package:xpd/src/api/body_limits.dart';
import 'package:xpd/src/api/events_route.dart';
import 'package:xpd/src/api/jobs/job_logs_route.dart';
import 'package:xpd/src/api/runners/runner_connect_route.dart';
import 'package:xpd/src/api/token_sockets.dart';
import 'package:xpd/src/api/trusted_proxies.dart';
import 'package:xpd/src/server/web_assets.dart';

/// A running engine HTTP server.
class XpdServer {
  new _(
    this._http,
    this._route,
    this._logRoute,
    this._runnerRoute,
    this._tokenSockets,
    this._tokens,
    this.routes,
  ) : uri = Uri(scheme: 'http', host: _http.address.host, port: _http.port);

  /// Binds [host]:[port] (port 0 picks a free one) and starts serving.
  ///
  /// Logs [EngineStarted] once the socket is bound. Loopback is the default:
  /// binding another address exposes the engine to the network. The event
  /// and log sockets of a token that expired close within [socketSweep].
  /// The web dashboard is served from [webDirectory] ([WebAssets]); without
  /// one, a root path that is not the API is a JSON `404`.
  static Future<XpdServer> start({
    required TokenService tokens,
    required PersonService people,
    required SignInCodeService signIn,
    required PublicUrlService publicUrl,
    required EventLog events,
    required ProjectService projects,
    required JobControl jobs,
    required JobLogs logs,
    required ArtifactService artifacts,
    required TestRunService tests,
    required CredentialService credentials,
    required DistributionCertificates certificates,
    required GitHubTokenService githubToken,
    required WorkflowService workflows,
    required WorkflowDispatcher dispatcher,
    required RunService runs,
    required ApprovalService approvals,
    required ReleaseService releases,
    required ReleaseNotesService releaseNotes,
    required HousekeepingService housekeeping,
    required RunnerService runners,
    required RunnerHub runnerHub,
    required RunnerArtifacts runnerArtifacts,
    required RunnerBundles runnerBundles,
    required EngineDoctor doctor,
    required SecretStore secrets,
    required Clock clock,
    required String engineVersion,
    String host = '127.0.0.1',
    int port = 0,
    String? webDirectory,
    TrustedProxies trustedProxies = TrustedProxies.none,
    BodyLimits limits = const BodyLimits(),
    Duration socketSweep = const Duration(seconds: 60),
    void Function(Object error, StackTrace stackTrace)? onError,
    void Function(String address, String why)? onRunnerRefused,
  }) async {
    final origins = AllowedOrigins(publicUrl);
    final tokenSockets = TokenSockets(
      tokens: tokens,
      clock: clock,
      sweepEvery: socketSweep,
    );
    final route = EventsRoute(
      events: events,
      clock: clock,
      origins: origins,
      tokens: tokenSockets,
    );
    final logRoute = JobLogsRoute(
      jobs: jobs,
      logs: logs,
      origins: origins,
      tokens: tokenSockets,
    );
    final runnerRoute = RunnerConnectRoute(runners: runners, hub: runnerHub);
    final api = buildApiHandler(
      tokens: tokens,
      people: people,
      signIn: signIn,
      publicUrl: publicUrl,
      origins: origins,
      events: route,
      projects: projects,
      jobs: jobs,
      jobLogs: logRoute,
      artifacts: artifacts,
      tests: tests,
      credentials: credentials,
      certificates: certificates,
      githubToken: githubToken,
      workflows: workflows,
      dispatcher: dispatcher,
      runs: runs,
      approvals: approvals,
      releases: releases,
      releaseNotes: releaseNotes,
      housekeeping: housekeeping,
      runners: runners,
      runnerConnect: runnerRoute,
      runnerArtifacts: runnerArtifacts,
      runnerBundles: runnerBundles,
      engineDoctor: doctor,
      secrets: secrets,
      engineVersion: engineVersion,
      trustedProxies: trustedProxies,
      limits: limits,
      site: WebAssets(directory: webDirectory, publicUrl: publicUrl).call,
      onError: onError,
      onRunnerRefused: onRunnerRefused,
    );
    final http = await shelf_io.serve(api.handler, host, port);
    events.append(
      EngineStarted(version: engineVersion, apiVersion: apiVersion),
    );
    return ._(
      http,
      route,
      logRoute,
      runnerRoute,
      tokenSockets,
      tokens,
      api.routes,
    );
  }

  final HttpServer _http;
  final EventsRoute _route;
  final JobLogsRoute _logRoute;
  final RunnerConnectRoute _runnerRoute;
  final TokenSockets _tokenSockets;
  final TokenService _tokens;

  /// The address clients connect to, for example `http://127.0.0.1:7480`.
  final Uri uri;

  /// Every route the API serves, in the order they were registered.
  final List<ApiRoute> routes;

  /// Stops accepting connections and closes every event, log and runner
  /// stream with code 1000 (normal closure), and the stream of revoked
  /// tokens ([TokenService.close]).
  Future<void> close() async {
    await _http.close();
    await _tokenSockets.close();
    await _tokens.close();
    await _logRoute.closeSockets();
    await _runnerRoute.closeSockets();
    await _route.closeSockets();
  }
}
