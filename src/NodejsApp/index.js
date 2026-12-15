// 1. Datadog Tracer DEVE ser inicializado antes de qualquer outro módulo
const tracer = require('dd-trace').init({
  logInjection: true,
  service: process.env.DD_SERVICE || 'notification-api',
  env: process.env.DD_ENV || 'production'
});

const express = require('express');
const winston = require('winston');
const Redis = require('ioredis');
const crypto = require('crypto');

// Logger estruturado em JSON com timestamp e correlação automática Datadog APM
const logger = winston.createLogger({
  level: 'info',
  format: winston.format.combine(
    winston.format.timestamp(),
    winston.format.json()
  ),
  transports: [new winston.transports.Console()]
});

// Helper de Anonimização Segura (LGPD / GDPR)
function hashEmail(email) {
  if (!email || typeof email !== 'string') return null;
  return crypto.createHash('sha256').update(email.trim().toLowerCase()).digest('hex');
}

// Redis client (auto-instrumented by dd-trace-js)
const redisHost = process.env.REDIS_HOST || 'redis.default.svc.cluster.local';
const redisPort = parseInt(process.env.REDIS_PORT || '6379', 10);
const redis = new Redis({
  host: redisHost,
  port: redisPort,
  retryStrategy(times) {
    const delay = Math.min(times * 100, 3000);
    return delay;
  },
  maxRetriesPerRequest: 3,
  lazyConnect: true
});

redis.connect().then(() => {
  logger.info(`Connected to Redis at ${redisHost}:${redisPort}`);
}).catch((err) => {
  logger.error('Initial Redis connection failed', { error: err.message });
});

const app = express();
app.use(express.json());

// Middleware de CORS para permitir requisições do frontend e propagação de headers de Tracing Datadog
app.use((req, res, next) => {
  res.header('Access-Control-Allow-Origin', '*');
  res.header('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  res.header('Access-Control-Allow-Headers', 'Origin, X-Requested-With, Content-Type, Accept, Authorization, traceparent, tracestate, x-datadog-trace-id, x-datadog-parent-id, x-datadog-origin, x-datadog-sampling-priority');
  if (req.method === 'OPTIONS') {
    return res.sendStatus(200);
  }
  next();
});

const port = parseInt(process.env.PORT || '3000', 10);

app.get('/health', (req, res) => {
  res.json({ status: 'ok', service: process.env.DD_SERVICE || 'notification-api' });
});

// ============================================================================
// FLUXO DE NOTIFICAÇÃO: CONFIRMAÇÃO DE CADASTRO E ENVIO DE E-MAIL
// ============================================================================

/**
 * Rota para cadastro e envio do e-mail de confirmação (Notification API / Register)
 * Enriquecimento do Span APM com atributos de auditoria e email do cliente
 */
app.post(['/api/register', '/cadastro', '/api/v1/notifications/send-confirmation', '/enviar-email-confirmacao'], async (req, res) => {
  const { email, registration_id, provider = 'sendgrid', user_id } = req.body;
  const activeSpan = tracer.scope().active();

  // Validação preliminar do formato do e-mail
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  if (!email || !emailRegex.test(email)) {
    if (activeSpan) {
      activeSpan.setTag('registration.event', 'confirmation_email_sent');
      activeSpan.setTag('registration.result', 'failure');
      activeSpan.setTag('registration.failure_reason', 'invalid_email');
      activeSpan.setTag('error', true);
    }

    logger.warn('Falha no envio de confirmação: e-mail inválido', {
      event: 'confirmation_email_failed',
      failure_reason: 'invalid_email',
      registration_id
    });

    return res.status(400).json({
      error: 'Invalid email address',
      failure_reason: 'invalid_email'
    });
  }

  const emailHash = hashEmail(email);

  // Enriquecimento do Span raiz com atributos padronizados Datadog
  if (activeSpan) {
    // 1. E-mail do cliente (conforme solicitado e padrão Datadog User Tracking)
    activeSpan.setTag('customer.email', email);             // Atributo customizado solicitado
    activeSpan.setTag('usr.email', email);                  // Padrão nativo Datadog User Tracking
    if (user_id) activeSpan.setTag('usr.id', String(user_id));

    // 2. Hash anonimizado para conformidade com LGPD/GDPR
    activeSpan.setTag('registration.email_hash', emailHash);

    // 3. Atributos de contexto do fluxo
    activeSpan.setTag('registration.event', 'confirmation_email_sent');
    activeSpan.setTag('registration.email_confirmed', false);
    activeSpan.setTag('email.provider', provider);
    if (registration_id) activeSpan.setTag('registration.id', registration_id);
  }

  // Sub-span customizado representando a chamada externa ao provedor de e-mail
  try {
    const deliveryResult = await tracer.trace('chamada.provedor.email', {
      resource: `send_email_${provider}`
    }, async (providerSpan) => {
      providerSpan.setTag('email.provider', provider);
      providerSpan.setTag('customer.email', email);
      providerSpan.setTag('email.recipient_hash', emailHash);

      // Simulação da chamada ao provedor (SendGrid, Mailgun, Amazon SES)
      if (email.includes('error-provider')) {
        throw new Error('Timeout or 503 from email provider gateway');
      }

      providerSpan.setTag('email.delivery_status', 'accepted');
      return { status: 'accepted', message_id: `msg-${Date.now()}` };
    });

    // Atualiza status de sucesso no span ativo
    if (activeSpan) {
      activeSpan.setTag('email.delivery_status', deliveryResult.status);
      activeSpan.setTag('registration.result', 'success');
    }

    logger.info('E-mail de confirmação enviado com sucesso pelo provedor', {
      event: 'confirmation_email_sent',
      registration_id,
      email_hash: emailHash,
      provider,
      status: deliveryResult.status
    });

    return res.status(201).json({
      message: 'Confirmation email sent successfully',
      registration_id,
      email_hash: emailHash,
      delivery_status: deliveryResult.status
    });

  } catch (err) {
    if (activeSpan) {
      activeSpan.setTag('registration.result', 'failure');
      activeSpan.setTag('registration.failure_reason', 'email_provider_error');
      activeSpan.setTag('error', true);
      activeSpan.setTag('error.message', err.message);
    }

    logger.error('Falha ao comunicar com provedor de e-mail', {
      event: 'confirmation_email_failed',
      registration_id,
      email_hash: emailHash,
      provider,
      failure_reason: 'email_provider_error',
      error: err.message
    });

    return res.status(500).json({
      error: 'Failed to deliver confirmation email',
      failure_reason: 'email_provider_error',
      details: err.message
    });
  }
});

/**
 * Rota para confirmar o e-mail através do token recebido pelo cliente
 */
app.post(['/api/v1/notifications/confirm-email', '/confirmar-email'], async (req, res) => {
  const { token, email } = req.body;
  const activeSpan = tracer.scope().active();
  const emailHash = hashEmail(email);

  if (activeSpan) {
    activeSpan.setTag('registration.event', 'email_confirmation_attempt');
    if (email) {
      activeSpan.setTag('customer.email', email);
      activeSpan.setTag('usr.email', email);
      activeSpan.setTag('registration.email_hash', emailHash);
    }
  }

  // Validação do token recebido (sem registrar o token bruto no span por segurança)
  if (!token || token === 'expired-token') {
    const failureReason = !token ? 'token_invalid' : 'token_expired';
    if (activeSpan) {
      activeSpan.setTag('confirmation.result', 'failure');
      activeSpan.setTag('confirmation.token_status', token ? 'expired' : 'missing');
      activeSpan.setTag('registration.failure_reason', failureReason);
      activeSpan.setTag('error', true);
    }

    logger.warn('Tentativa de confirmação de e-mail rejeitada', {
      event: 'email_confirmation_failed',
      failure_reason: failureReason,
      email_hash: emailHash
    });

    return res.status(400).json({
      error: 'Token inválido ou expirado',
      failure_reason: failureReason
    });
  }

  // Token válido: confirmação concluída com sucesso
  if (activeSpan) {
    activeSpan.setTag('confirmation.result', 'success');
    activeSpan.setTag('confirmation.token_status', 'valid');
    activeSpan.setTag('registration.email_confirmed', true);
    activeSpan.setTag('registration.result', 'success');
  }

  logger.info('E-mail do cliente confirmado com sucesso', {
    event: 'email_confirmed',
    email_hash: emailHash
  });

  return res.status(200).json({
    message: 'E-mail confirmado com sucesso',
    email_hash: emailHash,
    confirmed: true
  });
});

app.get('/', async (req, res) => {
  logger.info('Requisição recebida na rota raiz do Node.js');
  let hits = null;
  try {
    hits = await redis.incr('hit_count:nodejs-app');
    logger.info('Redis increment hit_count:nodejs-app', { hits });
  } catch (err) {
    logger.error('Redis increment failed', { error: err.message });
  }
  res.json({
    message: 'Hello from Node.js! Datadog APM is automatically tracing this.',
    service: 'nodejs-app',
    redis_hits: hits
  });
});

app.get('/redis', async (req, res) => {
  const key = req.query.key || 'test-key';
  const val = req.query.value;
  try {
    if (val !== undefined) {
      await redis.set(key, val);
      logger.info(`Redis SET ${key} = ${val}`);
      return res.json({ service: 'nodejs-app', action: 'set', key, value: val });
    } else {
      const value = await redis.get(key);
      const hits = await redis.incr('hit_count:nodejs-app:custom');
      logger.info(`Redis GET ${key} = ${value}, hits=${hits}`);
      return res.json({ service: 'nodejs-app', action: 'get', key, value, custom_hits: hits });
    }
  } catch (err) {
    logger.error('Redis operation error', { error: err.message, key });
    return res.status(500).json({ service: 'nodejs-app', error: err.message });
  }
});

app.listen(port, () => {
  logger.info(`App listening on port ${port}`);
});