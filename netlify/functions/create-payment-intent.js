// Netlify Function: create-payment-intent
// Creates a Stripe PaymentIntent for family portal invoice payments
// STRIPE_SECRET_KEY set in Netlify → Site settings → Environment variables

const piRateLimits = {};
function checkPiRateLimit(ip) {
  const now = Date.now();
  const key = ip || 'unknown';
  if (!piRateLimits[key]) piRateLimits[key] = [];
  piRateLimits[key] = piRateLimits[key].filter(t => now - t < 60000);
  if (piRateLimits[key].length >= 5) return false;
  piRateLimits[key].push(now);
  return true;
}

exports.handler = async (event) => {
  // Handle CORS preflight
  if (event.httpMethod === 'OPTIONS') {
    return {
      statusCode: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type'
      },
      body: ''
    };
  }

  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const clientIp = (event.headers && (event.headers['x-forwarded-for'] || event.headers['client-ip'])) || '';
  if (!checkPiRateLimit(clientIp)) {
    return { statusCode: 429, headers: { 'Access-Control-Allow-Origin': '*', 'Retry-After': '60' }, body: JSON.stringify({ error: 'Too many requests — try again in a minute' }) };
  }

  const STRIPE_SECRET_KEY = process.env.STRIPE_SECRET_KEY;
  if (!STRIPE_SECRET_KEY) {
    return { statusCode: 500, body: JSON.stringify({ error: 'Payment service not configured' }) };
  }

  let body;
  try {
    body = JSON.parse(event.body);
  } catch {
    return { statusCode: 400, body: JSON.stringify({ error: 'Invalid JSON body' }) };
  }

  const { amount, currency, description, clientName, invoiceId } = body;

  if (!amount || typeof amount !== 'number' || amount < 50) {
    return { statusCode: 400, body: JSON.stringify({ error: 'Invalid amount — must be a number in cents (minimum 50)' }) };
  }
  if (!clientName || !invoiceId) {
    return { statusCode: 400, body: JSON.stringify({ error: 'Missing clientName or invoiceId' }) };
  }

  const cur = (currency || 'aud').toLowerCase();
  if (cur !== 'aud') {
    return { statusCode: 400, body: JSON.stringify({ error: 'Only AUD is supported' }) };
  }

  const params = new URLSearchParams({
    amount: String(Math.round(amount)),
    currency: cur,
    description: description || ('Gigi Care Invoice #' + invoiceId),
    'metadata[invoiceId]': invoiceId,
    'metadata[clientName]': clientName,
    'metadata[source]': 'family_portal',
    'automatic_payment_methods[enabled]': 'true'
  });

  try {
    const response = await fetch('https://api.stripe.com/v1/payment_intents', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + STRIPE_SECRET_KEY,
        'Content-Type': 'application/x-www-form-urlencoded'
      },
      body: params.toString()
    });

    const data = await response.json();

    if (!response.ok) {
      console.error('Stripe error:', data.error);
      return {
        statusCode: 502,
        body: JSON.stringify({ error: data.error?.message || 'Payment intent creation failed' })
      };
    }

    return {
      statusCode: 200,
      headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' },
      body: JSON.stringify({
        clientSecret: data.client_secret,
        intentId: data.id,
        amount: data.amount,
        currency: data.currency
      })
    };

  } catch (err) {
    console.error('create-payment-intent error:', err.message);
    return { statusCode: 500, body: JSON.stringify({ error: 'Internal server error' }) };
  }
};
