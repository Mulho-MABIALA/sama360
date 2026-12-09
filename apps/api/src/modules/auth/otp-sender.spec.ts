import { OrangeSmsSender, otpMessage, SmsDeliveryError, TwilioSmsSender, TwilioVerifySender } from './otp-sender';

type Call = { url: string; init: RequestInit };

/** Faux fetch : enregistre les appels et rejoue des réponses prévues. */
function fakeFetch(responses: Array<{ status: number; body?: unknown }>) {
  const calls: Call[] = [];
  const http = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    const r = responses.shift() ?? { status: 500 };
    return new Response(r.body === undefined ? '' : JSON.stringify(r.body), {
      status: r.status,
    });
  }) as unknown as typeof fetch;
  return { http, calls };
}

describe('SMS de connexion', () => {
  it('message court, sans accent, un seul SMS', () => {
    const m = otpMessage('482913', 300);
    expect(m).toBe('XIM : votre code de connexion est 482913. Il expire dans 5 min. Ne le donnez a personne.');
    expect(m.length).toBeLessThanOrEqual(160);
    expect(/[^\x20-\x7e]/.test(m)).toBe(false);
  });

  describe('Orange', () => {
    const cfg = { clientId: 'id', clientSecret: 'secret', sender: '+2210000' };

    it('prend un jeton puis envoie au bon format', async () => {
      const { http, calls } = fakeFetch([
        { status: 200, body: { access_token: 'tok1', expires_in: 3600 } },
        { status: 201, body: {} },
      ]);
      await new OrangeSmsSender(cfg, 300, http).send('+221771234567', '123456');
      expect(calls[0].url).toBe('https://api.orange.com/oauth/v3/token');
      expect((calls[0].init.headers as Record<string, string>).Authorization).toBe(
        `Basic ${Buffer.from('id:secret').toString('base64')}`,
      );
      expect(calls[0].init.body).toBe('grant_type=client_credentials');
      expect(calls[1].url).toBe('https://api.orange.com/smsmessaging/v1/outbound/tel%3A%2B2210000/requests');
      expect((calls[1].init.headers as Record<string, string>).Authorization).toBe('Bearer tok1');
      const body = JSON.parse(calls[1].init.body as string);
      expect(body.outboundSMSMessageRequest).toMatchObject({
        address: 'tel:+221771234567',
        senderAddress: 'tel:+2210000',
        outboundSMSTextMessage: { message: expect.stringContaining('123456') },
      });
      expect(body.outboundSMSMessageRequest.senderName).toBeUndefined();
    });

    it('réutilise le jeton, et le renouvelle une fois s’il est refusé', async () => {
      const { http, calls } = fakeFetch([
        { status: 200, body: { access_token: 'tok1', expires_in: 3600 } },
        { status: 201 },
        { status: 401 },
        { status: 200, body: { access_token: 'tok2', expires_in: 3600 } },
        { status: 201 },
      ]);
      const sender = new OrangeSmsSender({ ...cfg, senderName: 'XIM' }, 300, http);
      await sender.send('+221771234567', '111111');
      await sender.send('+221771234567', '222222');
      expect(calls.map((c) => c.url.includes('token'))).toEqual([true, false, false, true, false]);
      expect((calls[4].init.headers as Record<string, string>).Authorization).toBe('Bearer tok2');
      expect(JSON.parse(calls[4].init.body as string).outboundSMSMessageRequest.senderName).toBe('XIM');
    });

    it('erreur claire si Orange refuse (crédit épuisé…)', async () => {
      const { http } = fakeFetch([
        { status: 200, body: { access_token: 'tok', expires_in: 3600 } },
        {
          status: 403,
          body: {
            requestError: { policyException: { text: 'Not enough credit' } },
          },
        },
      ]);
      await expect(new OrangeSmsSender(cfg, 300, http).send('+221771234567', '1')).rejects.toThrow(SmsDeliveryError);
    });
  });

  describe('Twilio', () => {
    it('envoie avec un expéditeur', async () => {
      const { http, calls } = fakeFetch([{ status: 201, body: { sid: 'SM1' } }]);
      await new TwilioSmsSender({ accountSid: 'AC1', authToken: 'tk', from: 'XIM' }, 300, http).send(
        '+221771234567',
        '654321',
      );
      expect(calls[0].url).toBe('https://api.twilio.com/2010-04-01/Accounts/AC1/Messages.json');
      const form = new URLSearchParams(calls[0].init.body as string);
      expect(form.get('To')).toBe('+221771234567');
      expect(form.get('From')).toBe('XIM');
      expect(form.get('Body')).toContain('654321');
    });

    it('ou avec un service de messagerie ; erreur si refus', async () => {
      const { http, calls } = fakeFetch([{ status: 201 }, { status: 400 }]);
      const s = new TwilioSmsSender({ accountSid: 'AC1', authToken: 'tk', messagingServiceSid: 'MG1' }, 300, http);
      await s.send('+221771234567', '1');
      expect(new URLSearchParams(calls[0].init.body as string).get('MessagingServiceSid')).toBe('MG1');
      await expect(s.send('+221771234567', '2')).rejects.toThrow('Twilio');
    });
  });

  describe('Twilio Verify (international : Sénégal, Côte d’Ivoire, Congo…)', () => {
    const cfg = { accountSid: 'AC1', authToken: 'tok', serviceSid: 'VA1', channel: 'sms' as const };
    const auth = `Basic ${Buffer.from('AC1:tok').toString('base64')}`;

    it('demande l’envoi : Twilio tire le code, en français', async () => {
      const { http, calls } = fakeFetch([{ status: 201, body: { status: 'pending' } }]);
      await new TwilioVerifySender(cfg, http).send('+225 07 08 09 10 11');
      expect(calls[0].url).toBe('https://verify.twilio.com/v2/Services/VA1/Verifications');
      expect((calls[0].init.headers as Record<string, string>).Authorization).toBe(auth);
      expect(calls[0].init.body).toBe('To=%2B2250708091011&Channel=sms&Locale=fr');
    });

    it('moyen choisi par le commerçant ; le moyen par défaut est proposé en premier', async () => {
      const { http, calls } = fakeFetch([
        { status: 201, body: {} },
        { status: 201, body: {} },
      ]);
      const s = new TwilioVerifySender({ ...cfg, channel: 'whatsapp', channels: ['sms', 'whatsapp', 'call'] }, http);
      expect(s.channels).toEqual(['whatsapp', 'sms', 'call']);
      // WhatsApp par défaut mais pas autorisé : jamais proposé
      const off = new TwilioVerifySender({ ...cfg, channel: 'whatsapp', channels: ['sms', 'call'] }, http);
      expect(off.channels).toEqual(['sms', 'call']);
      await s.send('+221781234567', '', 'call');
      expect(calls[0].init.body).toContain('Channel=call');
      await s.send('+221781234567');
      expect(calls[1].init.body).toContain('Channel=whatsapp');
    });

    it('WhatsApp si choisi (Twilio se replie sur le SMS)', async () => {
      const { http, calls } = fakeFetch([{ status: 201, body: {} }]);
      await new TwilioVerifySender({ ...cfg, channel: 'whatsapp' }, http).send('+242061234567');
      expect(calls[0].init.body).toContain('Channel=whatsapp');
    });

    it('vérifie le code chez Twilio', async () => {
      const { http, calls } = fakeFetch([
        { status: 200, body: { status: 'approved' } },
        { status: 200, body: { status: 'pending' } },
        { status: 404, body: { message: 'not found' } },
      ]);
      const s = new TwilioVerifySender(cfg, http);
      expect(await s.check('+221771234567', '123456')).toBe(true);
      expect(calls[0].url).toBe('https://verify.twilio.com/v2/Services/VA1/VerificationCheck');
      expect(calls[0].init.body).toBe('To=%2B221771234567&Code=123456');
      expect(await s.check('+221771234567', '000000')).toBe(false); // mauvais code
      expect(await s.check('+221771234567', '123456')).toBe(false); // expiré ou déjà utilisé
    });

    it('envoi refusé : erreur claire pour réessayer', async () => {
      const { http } = fakeFetch([{ status: 400, body: { message: 'Invalid parameter To' } }]);
      await expect(new TwilioVerifySender(cfg, http).send('+221771234567')).rejects.toBeInstanceOf(SmsDeliveryError);
    });
  });
});
