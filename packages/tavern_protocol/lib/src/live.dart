/// Where the staff app listens for `LiveEvent`s, with its session cookie.
const liveUpdatesPath = '/api/v1/ws';

/// The type of the event that says that open orders have changed. It says no
/// more: the app then fetches them again.
const ordersChangedEvent = 'orders.changed';

/// The type of the event that says that open bills have changed in a way that
/// leaves the orders as they were, such as a payment. Fetch them again after
/// [ordersChangedEvent] too.
const billsChangedEvent = 'bills.changed';

/// The type of the event that says that a guest has called the staff, or that
/// a call is done. Fetch the open calls again.
const tableCallsChangedEvent = 'calls.changed';

/// The type of the event that says that admins have changed the tables: their
/// names, zones, or places on the floor plan, or which ones there are. Fetch
/// again whatever names tables, such as the open bills and calls.
const tablesChangedEvent = 'tables.changed';

/// The type of the event that says that a fiscal receipt has moved on. Fetch
/// the receipts again.
const fiscalChangedEvent = 'fiscal.changed';

/// The type of the event that says that staff have changed the stock. Fetch it
/// again after [ordersChangedEvent] too, because orders take from it.
const stockChangedEvent = 'stock.changed';

/// The type of the event that says that guests need another code from now on.
/// Fetch it again.
const venueCodeChangedEvent = 'venueCode.changed';

/// The type of the event that says that staff have paused takeaway, or take
/// orders again. Fetch it again.
const takeawayChangedEvent = 'takeaway.changed';

/// The type of the event that says that the quiz has moved on, or that a table
/// has joined or answered. Fetch the quiz again.
const triviaChangedEvent = 'trivia.changed';

/// The type of the event that says that a guest has asked for a song, or that
/// staff have decided about one. Fetch the requests again.
const songsChangedEvent = 'songs.changed';

/// The type of the event that says that staff have ticked something off, or
/// that admins have changed the checklists. Fetch them again.
const checklistsChangedEvent = 'checklists.changed';

/// The type of the event that says that an admin has turned a part of Tavern on
/// or off. Fetch the bootstrap again.
const featuresChangedEvent = 'features.changed';

/// The type of the event that says that a guest has asked for a table or
/// cancelled, or that staff have answered. Fetch the reservations again.
const reservationsChangedEvent = 'reservations.changed';
