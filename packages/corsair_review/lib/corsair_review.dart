/// Review of a finished Corsair match, and advice in one that goes on.
library;

export 'src/cubit/match_review_cubit.dart';
export 'src/cubit/match_review_state.dart';
export 'src/reviewers/review_job.dart' show OpenReview, ReviewNews;
export 'src/thread/open_thread.dart'
    if (dart.library.js_interop) 'src/thread/open_thread_web.dart';
export 'src/ui/match_review_panel.dart';
