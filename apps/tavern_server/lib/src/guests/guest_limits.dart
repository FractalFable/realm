/// How many phones can share one address, because everybody on the venue's
/// Wi-Fi does. The limits per address below follow from it. They only hold back
/// floods: a table has limits of its own for what it sends.
const phonesPerAddress = 500;

/// What every phone can read of one kind in a minute. While something is open,
/// such as an order, the guest app asks every 15 seconds.
const readsPerAddress = phonesPerAddress * 4;

/// While a quiz is open on a phone, it asks every second.
const quizReadsPerAddress = phonesPerAddress * 60;

/// The shortest question and its answer take about 15 seconds.
const quizAnswersPerAddress = phonesPerAddress * 4;

/// Orders in a minute, and the same number of calls. When the bar is about to
/// close, everybody orders at once.
const ordersPerAddress = phonesPerAddress;

/// Online payments that start in a minute, for when everybody leaves at once.
const paymentsPerAddress = phonesPerAddress;

/// While somebody at the table pays online, every phone there asks for the bill
/// every 5 seconds.
const billReadsPerAddress = phonesPerAddress * 12;

/// What the payment service says about those payments, from a few addresses.
/// It can say more than one thing about each.
const paymentNoticesPerAddress = paymentsPerAddress * 4;

/// Song requests in a minute.
const songsPerAddress = phonesPerAddress;
