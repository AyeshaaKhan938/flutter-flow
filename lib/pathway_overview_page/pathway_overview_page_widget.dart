import '/custom_code/review_access.dart';
import '/auth/firebase_auth/auth_util.dart';
import '/backend/api_requests/api_calls.dart';
import '/backend/backend.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/flutter_flow_widgets.dart';
import '/custom_code/actions/index.dart' as actions;
import '/flutter_flow/custom_functions.dart' as functions;
import '/index.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:percent_indicator/percent_indicator.dart';
import 'package:provider/provider.dart';
import 'pathway_overview_page_model.dart';
import '/custom_code/languages/language_registry.dart';
import '/custom_code/pathway_progression.dart';
import '/custom_code/widgets/pathway_cover.dart';
export 'pathway_overview_page_model.dart';

/// Shows a pathway's lessons and progress; entry point into the Daily Lesson
/// reader.
class PathwayOverviewPageWidget extends StatefulWidget {
  const PathwayOverviewPageWidget({
    super.key,
    this.pathwayId,
  });

  final String? pathwayId;

  static String routeName = 'PathwayOverviewPage';
  static String routePath = '/pathway/overview';

  @override
  State<PathwayOverviewPageWidget> createState() =>
      _PathwayOverviewPageWidgetState();
}

class _PathwayOverviewPageWidgetState extends State<PathwayOverviewPageWidget> {
  late PathwayOverviewPageModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => PathwayOverviewPageModel());

    // On page load action.
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      await actions.ensureFirestoreOfflinePersistence();
      // Core journey lock / completion (lessons + quizzes at 80%+), loaded
      // alongside the pathway so locked deep links never show lessons.
      PathwayProgressionService.instance.refresh().then((progression) {
        _progression = progression;
        _progressionLoaded = true;
        safeSetState(() {});
        PathwayProgressionService.instance.issueEarnedCertificates(progression);
      }, onError: (_) {
        _progressionLoaded = true;
        safeSetState(() {});
      });
      _model.progressResult = await GetPathwayProgressCall.call(
        authToken: currentJwtToken,
        pathwayId: widget.pathwayId,
      );

      if ((_model.progressResult?.succeeded ?? true)) {
        _model.memberLanguage = PathwayProgressResponseStruct.maybeFromMap(
                (_model.progressResult?.jsonBody ?? ''))
            ?.preferredLanguage;
        // CMS-added languages: the device choice wins (backend reports English).
        _model.memberLanguage =
            LanguageRegistry.resolveMemberLanguage(_model.memberLanguage);
        safeSetState(() {});
        _model.completedCount = PathwayProgressResponseStruct.maybeFromMap(
                (_model.progressResult?.jsonBody ?? ''))
            ?.completedCount;
        safeSetState(() {});
        _model.totalLessons = PathwayProgressResponseStruct.maybeFromMap(
                (_model.progressResult?.jsonBody ?? ''))
            ?.totalLessons;
        safeSetState(() {});
        _model.pathwayTitle = PathwayProgressResponseStruct.maybeFromMap(
                (_model.progressResult?.jsonBody ?? ''))
            ?.pathwayTitle;
        safeSetState(() {});
        _model.completedLessonsCsv = PathwayProgressResponseStruct.maybeFromMap(
          (_model.progressResult?.jsonBody ?? ''),
        )?.completedLessonsCsv;
        _model.completedLessonsCsv =
            _completedLessonsIncludingPending(_model.completedLessonsCsv);
        safeSetState(() {});
        _model.loadedLessons = await queryLessonsRecordOnce(
          queryBuilder: (lessonsRecord) => lessonsRecord.where(
            'status',
            isEqualTo: 'published',
          ),
          // Lessons are filtered by pathway on the client, so load them all.
          limit: 1000,
        );
        _model.lessonsList =
            _model.loadedLessons!.toList().cast<LessonsRecord>();
        _reconcilePathwayLessonCounts();
        safeSetState(() {});
        await actions.persistPathwayProgressLocal(
          _model.completedLessonsCsv,
          _model.completedCount,
          _model.totalLessons,
          PathwayProgressResponseStruct.maybeFromMap(
                  (_model.progressResult?.jsonBody ?? ''))
              ?.pathwayTitle,
        );
      } else {
        _model.overviewDeviceLanguage = await actions.deviceContentLanguage();
        _model.memberLanguage = _model.overviewDeviceLanguage;
        safeSetState(() {});
        _model.completedCount = FFAppState().localCompletedCount;
        safeSetState(() {});
        _model.totalLessons = FFAppState().localTotalLessons;
        safeSetState(() {});
        _model.pathwayTitle = FFAppState().localPathwayTitle;
        safeSetState(() {});
        _model.completedLessonsCsv =
            _completedLessonsIncludingPending(FFAppState().localProgressCsv);
        safeSetState(() {});
        _model.loadedLessonsOffline = await queryLessonsRecordOnce(
          queryBuilder: (lessonsRecord) => lessonsRecord.where(
            'status',
            isEqualTo: 'published',
          ),
          // Lessons are filtered by pathway on the client, so load them all.
          limit: 1000,
        );
        _model.lessonsList =
            _model.loadedLessonsOffline!.toList().cast<LessonsRecord>();
        _reconcilePathwayLessonCounts();
        safeSetState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Showing last saved progress (offline or unreachable).',
              style: TextStyle(),
            ),
            duration: Duration(milliseconds: 4000),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _model.dispose();

    super.dispose();
  }

  PathwayProgression? _progression;
  bool _progressionLoaded = false;

  PathwayStatus? get _status => _progression?.statusFor(widget.pathwayId);

  /// A core pathway whose previous core pathway is not completed yet.

  /// The first earlier lesson of this pathway that is not yet completed,
  /// or null when [lesson] may be opened. Members may finish several
  /// lessons a day, but always in order.
  LessonsRecord? _firstIncompleteBefore(LessonsRecord lesson) {
    if (ReviewAccess.isReviewer) {
      return null;
    }
    final earlier = _model.lessonsList
        .where((l) =>
            l.pathwayId == widget.pathwayId &&
            l.status == 'published' &&
            l.dayNumber < lesson.dayNumber)
        .toList()
      ..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
    for (final l in earlier) {
      final done =
          functions.isLessonComplete(_model.completedLessonsCsv, l.stableId) ??
              false;
      if (!done) {
        return l;
      }
    }
    return null;
  }

  /// Come & See quizzes open only after their gating lesson is complete.
  static const _kComeAndSeeQuizLessons = {
    'come-and-see-quiz-1': 'LESSON-COME-007',
    'come-and-see-quiz-2': 'LESSON-COME-014',
  };

  bool _quizUnlocked(String quizId) =>
      ReviewAccess.isReviewer ||
      (functions.isLessonComplete(
              _model.completedLessonsCsv, _kComeAndSeeQuizLessons[quizId]!) ??
          false);

  void _reconcilePathwayLessonCounts() {
    final counts = lessonProgressCounts(
      _model.lessonsList
          .where((lesson) =>
              lesson.pathwayId == widget.pathwayId &&
              lesson.status == 'published')
          .map((lesson) => lesson.stableId),
      _model.completedLessonsCsv,
    );
    _model.completedCount = counts.completed;
    _model.totalLessons = counts.total;
  }

  String _completedLessonsIncludingPending(String? savedCsv) {
    final pending = FFAppState().pendingOfflineWrites;
    final queuedIds = <String>[];
    final entries = pending is Map ? pending['progress'] : null;
    if (entries is List) {
      for (final entry in entries) {
        if (entry is! Map ||
            entry['userId'] != currentUserUid ||
            entry['pathwayId'] != widget.pathwayId) {
          continue;
        }
        final lessonIds = entry['completedLessons'];
        if (lessonIds is List) {
          queuedIds.addAll(lessonIds.whereType<String>());
        }
      }
    }
    return mergeCompletedLessonIds(savedCsv, queuedIds);
  }

  bool get _isLocked =>
      (_status?.isCore ?? false) && !(_status?.unlocked ?? true);

  String _t(String english, [Map<String, String> args = const {}]) =>
      progressionText(english, _model.memberLanguage, args);

  void _openPathway(String pathwayId) {
    context.pushNamed(
      PathwayOverviewPageWidget.routeName,
      queryParameters: {
        'pathwayId': serializeParam(pathwayId, ParamType.String),
      }.withoutNulls,
    );
  }

  void _openCertificate(String certificateId) {
    context.pushNamed(
      CertificatePageWidget.routeName,
      queryParameters: {
        'pathwayId': serializeParam(certificateId, ParamType.String),
      }.withoutNulls,
    );
  }

  /// Shown instead of the lessons when this core pathway is still locked.
  Widget _buildLockedCard() {
    final theme = FlutterFlowTheme.of(context);
    final blocking = _status?.lockedBy;
    final blockingTitle =
        blocking?.title.forLanguage(_model.memberLanguage) ?? '';
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: theme.secondaryBackground,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: theme.alternate, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.lock_outline, color: theme.secondaryText, size: 36.0),
          const SizedBox(height: 8.0),
          Text(
            _t('This pathway is locked'),
            textAlign: TextAlign.center,
            style: theme.titleLarge.override(
              font: GoogleFonts.inter(fontWeight: FontWeight.w600),
              letterSpacing: 0.0,
            ),
          ),
          const SizedBox(height: 8.0),
          Text(
            _t('Complete {title}, including all its lessons and quizzes (80% or higher), to unlock this pathway.',
                {'title': blockingTitle}),
            textAlign: TextAlign.center,
            style: theme.bodyMedium.override(
              font: GoogleFonts.inter(),
              color: theme.secondaryText,
              letterSpacing: 0.0,
            ),
          ),
          const SizedBox(height: 16.0),
          if (blocking != null)
            FFButtonWidget(
              onPressed: () => _openPathway(blocking.stableId),
              text: _t('Go to {title}', {'title': blockingTitle}),
              options: FFButtonOptions(
                width: double.infinity,
                height: 48.0,
                color: theme.secondary,
                textStyle: TextStyle(color: theme.primaryText),
                borderRadius: BorderRadius.circular(16.0),
              ),
            ),
          const SizedBox(height: 8.0),
          FFButtonWidget(
            onPressed: () => context.pushNamed(PathwayListPageWidget.routeName),
            text: _t('Explore pathways'),
            options: FFButtonOptions(
              width: double.infinity,
              height: 48.0,
              color: Colors.transparent,
              textStyle: TextStyle(color: theme.primaryText),
              elevation: 0.0,
              borderSide: BorderSide(color: theme.tertiary, width: 1.0),
              borderRadius: BorderRadius.circular(16.0),
            ),
          ),
        ],
      ),
    );
  }

  /// Shown once every lesson is complete and every quiz passed at 80%+.
  Widget _buildCompletionCard() {
    final theme = FlutterFlowTheme.of(context);
    final status = _status;
    final progression = _progression;
    final next = (status?.isCore ?? false)
        ? progression?.nextCoreAfter(widget.pathwayId)
        : null;
    final showCoreCertificate = (status?.isCore ?? false) &&
        next == null &&
        (progression?.coreJourneyCompleted ?? false);
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: theme.secondaryBackground,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: theme.secondary, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.emoji_events_outlined, color: theme.secondary, size: 36.0),
          const SizedBox(height: 8.0),
          Text(
            _t('Pathway complete!'),
            textAlign: TextAlign.center,
            style: theme.titleLarge.override(
              font: GoogleFonts.inter(fontWeight: FontWeight.w600),
              letterSpacing: 0.0,
            ),
          ),
          const SizedBox(height: 8.0),
          Text(
            _t('Well done. You finished every lesson and passed every quiz.'),
            textAlign: TextAlign.center,
            style: theme.bodyMedium.override(
              font: GoogleFonts.inter(),
              color: theme.secondaryText,
              letterSpacing: 0.0,
            ),
          ),
          const SizedBox(height: 16.0),
          FFButtonWidget(
            onPressed: () => _openCertificate(widget.pathwayId ?? ''),
            text: _t('View certificate'),
            icon: const Icon(Icons.workspace_premium_outlined, size: 18.0),
            options: FFButtonOptions(
              width: double.infinity,
              height: 48.0,
              color: theme.secondary,
              textStyle: TextStyle(color: theme.primaryText),
              iconColor: theme.primaryText,
              borderRadius: BorderRadius.circular(16.0),
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 8.0),
            FFButtonWidget(
              onPressed: () => _openPathway(next.stableId),
              text: _t('Continue to {title}', {
                'title': next.pathway.title.forLanguage(_model.memberLanguage),
              }),
              options: FFButtonOptions(
                width: double.infinity,
                height: 48.0,
                color: theme.primary,
                textStyle: const TextStyle(color: Colors.white),
                borderRadius: BorderRadius.circular(16.0),
              ),
            ),
          ],
          if (showCoreCertificate) ...[
            const SizedBox(height: 8.0),
            FFButtonWidget(
              onPressed: () => _openCertificate(kCoreCertificateId),
              text: _t('View Commissioning Certificate'),
              options: FFButtonOptions(
                width: double.infinity,
                height: 48.0,
                color: theme.primary,
                textStyle: const TextStyle(color: Colors.white),
                borderRadius: BorderRadius.circular(16.0),
              ),
            ),
          ],
          const SizedBox(height: 8.0),
          FFButtonWidget(
            onPressed: () => context.pushNamed(PathwayListPageWidget.routeName),
            text: _t('Explore pathways'),
            options: FFButtonOptions(
              width: double.infinity,
              height: 48.0,
              color: Colors.transparent,
              textStyle: TextStyle(color: theme.primaryText),
              elevation: 0.0,
              borderSide: BorderSide(color: theme.tertiary, width: 1.0),
              borderRadius: BorderRadius.circular(16.0),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<FFAppState>();

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: FlutterFlowTheme.of(context).primaryBackground,
        appBar: AppBar(
          backgroundColor: FlutterFlowTheme.of(context).primaryBackground,
          automaticallyImplyLeading: true,
          title: Text(
            _model.pathwayTitle!,
            style: FlutterFlowTheme.of(context).titleLarge.override(
                  font: GoogleFonts.inter(
                    fontWeight:
                        FlutterFlowTheme.of(context).titleLarge.fontWeight,
                    fontStyle:
                        FlutterFlowTheme.of(context).titleLarge.fontStyle,
                  ),
                  letterSpacing: 0.0,
                  fontWeight:
                      FlutterFlowTheme.of(context).titleLarge.fontWeight,
                  fontStyle: FlutterFlowTheme.of(context).titleLarge.fontStyle,
                ),
          ),
          actions: [],
          centerTitle: true,
          elevation: 0.0,
        ),
        body: SafeArea(
          top: true,
          child: Padding(
            padding: EdgeInsets.all(20.0),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Same official cover as the pathway card and preview.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20.0),
                    child: PathwayCover(
                      pathwayId: widget.pathwayId ?? '',
                      coverUrl: (_status?.pathway.snapshotData['coverImageUrl']
                              as String?) ??
                          '',
                      height: 260.0,
                      locked: _isLocked,
                    ),
                  ),
                  if (_isLocked) _buildLockedCard(),
                  if (!_isLocked && (_status?.completed ?? false))
                    _buildCompletionCard(),
                  if (_model.pathwayTitle == 'Pathway')
                    Row(
                      mainAxisSize: MainAxisSize.max,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        CircularPercentIndicator(
                          percent: 0.0,
                          radius: 11.0,
                          lineWidth: 3.0,
                          animation: false,
                          animateFromLastPercent: true,
                        ),
                        Text(
                          FFLocalizations.of(context).getText(
                            'ptjcyd50' /* Loading… */,
                          ),
                          style: FlutterFlowTheme.of(context)
                              .bodyMedium
                              .override(
                                font: GoogleFonts.inter(
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .bodyMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .bodyMedium
                                      .fontStyle,
                                ),
                                color:
                                    FlutterFlowTheme.of(context).secondaryText,
                                letterSpacing: 0.0,
                                fontWeight: FlutterFlowTheme.of(context)
                                    .bodyMedium
                                    .fontWeight,
                                fontStyle: FlutterFlowTheme.of(context)
                                    .bodyMedium
                                    .fontStyle,
                              ),
                        ),
                      ].divide(SizedBox(width: 10.0)),
                    ),
                  Text(
                    FFLocalizations.of(context).getText(
                      '628s6g31' /* Complete each lesson at your o... */,
                    ),
                    style: FlutterFlowTheme.of(context).bodyMedium.override(
                          font: GoogleFonts.inter(
                            fontWeight: FlutterFlowTheme.of(context)
                                .bodyMedium
                                .fontWeight,
                            fontStyle: FlutterFlowTheme.of(context)
                                .bodyMedium
                                .fontStyle,
                          ),
                          color: FlutterFlowTheme.of(context).secondaryText,
                          letterSpacing: 0.0,
                          fontWeight: FlutterFlowTheme.of(context)
                              .bodyMedium
                              .fontWeight,
                          fontStyle:
                              FlutterFlowTheme.of(context).bodyMedium.fontStyle,
                        ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        FFLocalizations.of(context).getText(
                          'zquctcb5' /* Progress: */,
                        ),
                        style:
                            FlutterFlowTheme.of(context).labelMedium.override(
                                  font: GoogleFonts.inter(
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontStyle,
                                  ),
                                  color: FlutterFlowTheme.of(context).tertiary,
                                  letterSpacing: 0.0,
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                      ),
                      Text(
                        _model.completedCount!.toString(),
                        style:
                            FlutterFlowTheme.of(context).labelMedium.override(
                                  font: GoogleFonts.inter(
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontStyle,
                                  ),
                                  color: FlutterFlowTheme.of(context).tertiary,
                                  letterSpacing: 0.0,
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                      ),
                      Text(
                        FFLocalizations.of(context).getText(
                          '10pobw15' /* of */,
                        ),
                        style:
                            FlutterFlowTheme.of(context).labelMedium.override(
                                  font: GoogleFonts.inter(
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontStyle,
                                  ),
                                  color: FlutterFlowTheme.of(context).tertiary,
                                  letterSpacing: 0.0,
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                      ),
                      Text(
                        _model.totalLessons!.toString(),
                        style:
                            FlutterFlowTheme.of(context).labelMedium.override(
                                  font: GoogleFonts.inter(
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontStyle,
                                  ),
                                  color: FlutterFlowTheme.of(context).tertiary,
                                  letterSpacing: 0.0,
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                      ),
                      Text(
                        FFLocalizations.of(context).getText(
                          '0lligapo' /* lessons complete */,
                        ),
                        style:
                            FlutterFlowTheme.of(context).labelMedium.override(
                                  font: GoogleFonts.inter(
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .labelMedium
                                        .fontStyle,
                                  ),
                                  color: FlutterFlowTheme.of(context).tertiary,
                                  letterSpacing: 0.0,
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                      ),
                    ].divide(SizedBox(width: 4.0)),
                  ),
                  if (!_progressionLoaded)
                    Center(
                      child: SizedBox(
                        width: 24.0,
                        height: 24.0,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: FlutterFlowTheme.of(context).primary,
                        ),
                      ),
                    ),
                  // The Come & See quiz shortcuts belong to that pathway only;
                  // other pathways open their quizzes after the gating lesson.
                  if (_progressionLoaded &&
                      !_isLocked &&
                      widget.pathwayId == 'come-and-see')
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          FFLocalizations.of(context).getText(
                            '8la73y6n' /* Quizzes */,
                          ),
                          style:
                              FlutterFlowTheme.of(context).titleMedium.override(
                                    font: GoogleFonts.inter(
                                      fontWeight: FlutterFlowTheme.of(context)
                                          .titleMedium
                                          .fontWeight,
                                      fontStyle: FlutterFlowTheme.of(context)
                                          .titleMedium
                                          .fontStyle,
                                    ),
                                    color: FlutterFlowTheme.of(context).primary,
                                    letterSpacing: 0.0,
                                    fontWeight: FlutterFlowTheme.of(context)
                                        .titleMedium
                                        .fontWeight,
                                    fontStyle: FlutterFlowTheme.of(context)
                                        .titleMedium
                                        .fontStyle,
                                  ),
                        ),
                        Text(
                          FFLocalizations.of(context).getText(
                            'tk5n04z3' /* Quiz 1 after Lesson 7 · Quiz 2... */,
                          ),
                          style: FlutterFlowTheme.of(context)
                              .labelMedium
                              .override(
                                font: GoogleFonts.inter(
                                  fontWeight: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontWeight,
                                  fontStyle: FlutterFlowTheme.of(context)
                                      .labelMedium
                                      .fontStyle,
                                ),
                                color:
                                    FlutterFlowTheme.of(context).secondaryText,
                                letterSpacing: 0.0,
                                fontWeight: FlutterFlowTheme.of(context)
                                    .labelMedium
                                    .fontWeight,
                                fontStyle: FlutterFlowTheme.of(context)
                                    .labelMedium
                                    .fontStyle,
                              ),
                        ),
                        FFButtonWidget(
                          onPressed: !_quizUnlocked('come-and-see-quiz-1')
                              ? null
                              : () async {
                                  context.pushNamed(
                                    QuizPageWidget.routeName,
                                    queryParameters: {
                                      'pathwayId': serializeParam(
                                        widget.pathwayId,
                                        ParamType.String,
                                      ),
                                      'quizId': serializeParam(
                                        'come-and-see-quiz-1',
                                        ParamType.String,
                                      ),
                                    }.withoutNulls,
                                  );
                                },
                          icon: _quizUnlocked('come-and-see-quiz-1')
                              ? null
                              : Icon(Icons.lock_outline_rounded, size: 18.0),
                          text: FFLocalizations.of(context).getText(
                            'cp7vkmln' /* Take Come & See Quiz 1 */,
                          ),
                          options: FFButtonOptions(
                            width: double.infinity,
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 0.0, 0.0, 0.0),
                            iconPadding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 0.0, 0.0, 0.0),
                            color: FlutterFlowTheme.of(context).secondary,
                            textStyle: TextStyle(
                              color: FlutterFlowTheme.of(context).primaryText,
                            ),
                            disabledColor:
                                FlutterFlowTheme.of(context).alternate,
                            disabledTextColor:
                                FlutterFlowTheme.of(context).secondaryText,
                            borderRadius: BorderRadius.circular(12.0),
                          ),
                        ),
                        FFButtonWidget(
                          onPressed: !_quizUnlocked('come-and-see-quiz-2')
                              ? null
                              : () async {
                                  context.pushNamed(
                                    QuizPageWidget.routeName,
                                    queryParameters: {
                                      'pathwayId': serializeParam(
                                        widget.pathwayId,
                                        ParamType.String,
                                      ),
                                      'quizId': serializeParam(
                                        'come-and-see-quiz-2',
                                        ParamType.String,
                                      ),
                                    }.withoutNulls,
                                  );
                                },
                          icon: _quizUnlocked('come-and-see-quiz-2')
                              ? null
                              : Icon(Icons.lock_outline_rounded, size: 18.0),
                          text: FFLocalizations.of(context).getText(
                            'm9uk4ao4' /* Take Come & See Quiz 2 */,
                          ),
                          options: FFButtonOptions(
                            width: double.infinity,
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 0.0, 0.0, 0.0),
                            iconPadding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 0.0, 0.0, 0.0),
                            color: FlutterFlowTheme.of(context).secondary,
                            textStyle: TextStyle(
                              color: FlutterFlowTheme.of(context).primaryText,
                            ),
                            disabledColor:
                                FlutterFlowTheme.of(context).alternate,
                            disabledTextColor:
                                FlutterFlowTheme.of(context).secondaryText,
                            borderRadius: BorderRadius.circular(12.0),
                          ),
                        ),
                      ].divide(SizedBox(height: 8.0)),
                    ),
                  if (_progressionLoaded && !_isLocked)
                    Builder(
                      builder: (context) {
                        // Only this pathway's lessons. Hiding the others
                        // left their separators as blank space in the list.
                        final lessonsListItem = _model.lessonsList
                            .where((l) => l.pathwayId == widget.pathwayId)
                            .toList()
                          ..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));

                        return ListView.separated(
                          padding: EdgeInsets.zero,
                          primary: false,
                          shrinkWrap: true,
                          scrollDirection: Axis.vertical,
                          itemCount: lessonsListItem.length,
                          separatorBuilder: (_, __) => SizedBox(height: 8.0),
                          itemBuilder: (context, lessonsListItemIndex) {
                            final lessonsListItemItem =
                                lessonsListItem[lessonsListItemIndex];
                            return Visibility(
                              visible: lessonsListItemItem.pathwayId ==
                                  widget.pathwayId,
                              child: InkWell(
                                splashColor: Colors.transparent,
                                focusColor: Colors.transparent,
                                hoverColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                onTap: () async {
                                  // Lessons are taken in order (any number per
                                  // day): earlier lessons must be completed.
                                  final blocking = _firstIncompleteBefore(
                                      lessonsListItemItem);
                                  if (blocking != null) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(_t(
                                            'Complete lesson {n} first.',
                                            {'n': '${blocking.dayNumber}'})),
                                      ),
                                    );
                                    return;
                                  }
                                  context.pushNamed(
                                    DailyLessonPageWidget.routeName,
                                    queryParameters: {
                                      'pathwayId': serializeParam(
                                        widget.pathwayId,
                                        ParamType.String,
                                      ),
                                      'lessonId': serializeParam(
                                        lessonsListItemItem.stableId,
                                        ParamType.String,
                                      ),
                                    }.withoutNulls,
                                  );
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: FlutterFlowTheme.of(context)
                                        .secondaryBackground,
                                    borderRadius: BorderRadius.circular(14.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.all(14.0),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.max,
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Flexible(
                                          flex: 1,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.start,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (![
                                                'es',
                                                'ur'
                                              ].contains(_model.memberLanguage))
                                                Text(
                                                  lessonsListItemItem.title
                                                      .forLanguage(_model
                                                          .memberLanguage),
                                                  style: FlutterFlowTheme.of(
                                                          context)
                                                      .titleSmall
                                                      .override(
                                                        font: GoogleFonts.inter(
                                                          fontWeight:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontWeight,
                                                          fontStyle:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontStyle,
                                                        ),
                                                        letterSpacing: 0.0,
                                                        fontWeight:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontWeight,
                                                        fontStyle:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontStyle,
                                                      ),
                                                ),
                                              if (_model.memberLanguage == 'es')
                                                Text(
                                                  lessonsListItemItem.title
                                                      .forLanguage('es'),
                                                  style: FlutterFlowTheme.of(
                                                          context)
                                                      .titleSmall
                                                      .override(
                                                        font: GoogleFonts.inter(
                                                          fontWeight:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontWeight,
                                                          fontStyle:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontStyle,
                                                        ),
                                                        letterSpacing: 0.0,
                                                        fontWeight:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontWeight,
                                                        fontStyle:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontStyle,
                                                      ),
                                                ),
                                              if (_model.memberLanguage == 'ur')
                                                Text(
                                                  lessonsListItemItem.title
                                                      .forLanguage('ur'),
                                                  style: FlutterFlowTheme.of(
                                                          context)
                                                      .titleSmall
                                                      .override(
                                                        font: GoogleFonts.inter(
                                                          fontWeight:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontWeight,
                                                          fontStyle:
                                                              FlutterFlowTheme.of(
                                                                      context)
                                                                  .titleSmall
                                                                  .fontStyle,
                                                        ),
                                                        letterSpacing: 0.0,
                                                        fontWeight:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontWeight,
                                                        fontStyle:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .titleSmall
                                                                .fontStyle,
                                                      ),
                                                ),
                                              Text(
                                                lessonsListItemItem
                                                    .scriptureRef,
                                                style: FlutterFlowTheme.of(
                                                        context)
                                                    .labelSmall
                                                    .override(
                                                      font: GoogleFonts.inter(
                                                        fontWeight:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .labelSmall
                                                                .fontWeight,
                                                        fontStyle:
                                                            FlutterFlowTheme.of(
                                                                    context)
                                                                .labelSmall
                                                                .fontStyle,
                                                      ),
                                                      color:
                                                          FlutterFlowTheme.of(
                                                                  context)
                                                              .secondaryText,
                                                      letterSpacing: 0.0,
                                                      fontWeight:
                                                          FlutterFlowTheme.of(
                                                                  context)
                                                              .labelSmall
                                                              .fontWeight,
                                                      fontStyle:
                                                          FlutterFlowTheme.of(
                                                                  context)
                                                              .labelSmall
                                                              .fontStyle,
                                                    ),
                                              ),
                                            ].divide(SizedBox(height: 4.0)),
                                          ),
                                        ),
                                        if (functions.isLessonComplete(
                                                _model.completedLessonsCsv,
                                                lessonsListItemItem.stableId) ??
                                            true)
                                          Text(
                                            FFLocalizations.of(context).getText(
                                              'bnbr5hsc' /* Done */,
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .labelMedium
                                                .override(
                                                  font: GoogleFonts.inter(
                                                    fontWeight:
                                                        FlutterFlowTheme.of(
                                                                context)
                                                            .labelMedium
                                                            .fontWeight,
                                                    fontStyle:
                                                        FlutterFlowTheme.of(
                                                                context)
                                                            .labelMedium
                                                            .fontStyle,
                                                  ),
                                                  color: FlutterFlowTheme.of(
                                                          context)
                                                      .success,
                                                  letterSpacing: 0.0,
                                                  fontWeight:
                                                      FlutterFlowTheme.of(
                                                              context)
                                                          .labelMedium
                                                          .fontWeight,
                                                  fontStyle:
                                                      FlutterFlowTheme.of(
                                                              context)
                                                          .labelMedium
                                                          .fontStyle,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                ].divide(SizedBox(height: 16.0)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
