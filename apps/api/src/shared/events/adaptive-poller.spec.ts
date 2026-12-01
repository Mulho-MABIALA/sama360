import { AdaptivePoller, wake } from './adaptive-poller';

describe('AdaptivePoller', () => {
  it('ralentit quand il n’y a rien à faire, jusqu’au maximum', async () => {
    const p = new AdaptivePoller('outbox', async () => 0, 1000, 8000);
    expect(await p.tick()).toBe(2000);
    expect(await p.tick()).toBe(4000);
    expect(await p.tick()).toBe(8000);
    expect(await p.tick()).toBe(8000);
    p.stop();
  });

  it('repart au plus vite dès qu’il y a du travail', async () => {
    let work = 0;
    const p = new AdaptivePoller('outbox', async () => work, 1000, 600_000);
    for (let i = 0; i < 12; i++) await p.tick();
    expect(p.currentDelay).toBe(600_000);
    work = 3;
    expect(await p.tick()).toBe(1000);
    p.stop();
  });

  it('se réveille quand le serveur met un événement en file', async () => {
    jest.useFakeTimers();
    const run = jest.fn(async () => 0);
    const p = new AdaptivePoller('push', run, 10_000, 600_000);
    p.start();
    await jest.advanceTimersByTimeAsync(0);
    expect(run).toHaveBeenCalledTimes(1);
    for (let i = 0; i < 6; i++) await p.tick();
    expect(p.currentDelay).toBe(600_000);
    wake('push');
    expect(p.currentDelay).toBe(10_000);
    await jest.advanceTimersByTimeAsync(300);
    expect(run).toHaveBeenCalledTimes(8);
    wake('outbox'); // autre file : sans effet
    p.stop();
    jest.useRealTimers();
  });

  it('une erreur compte comme un tour vide', async () => {
    const errors: string[] = [];
    const p = new AdaptivePoller('outbox', async () => { throw new Error('base injoignable'); }, 1000, 8000, (e) => errors.push(e.message));
    expect(await p.tick()).toBe(2000);
    expect(errors).toEqual(['base injoignable']);
    p.stop();
  });
});
