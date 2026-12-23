/// Where the staff app listens for `LiveEvent`s, with its session cookie.
const liveUpdatesPath = '/api/v1/ws';

/// The type of the event that says that open orders have changed. It says no
/// more: the app then fetches them again.
const ordersChangedEvent = 'orders.changed';
