/// Review of a finished Corsair match, and advice in one that goes on.
library;

export 'src/coach/open_coach.dart'
    if (dart.library.js_interop) 'src/coach/open_coach_web.dart';
export 'src/cubit/match_review_cubit.dart';
export 'src/cubit/match_review_state.dart';
export 'src/reviewers/review_job.dart' show OpenReview, ReviewNews;
export 'src/ui/match_review_panel.dart';
