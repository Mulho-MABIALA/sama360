/**
 * Vérification périodique qui ralentit quand il n'y a rien à faire.
 *
 * Pourquoi : la base Neon s'endort après 5 minutes sans requête, et l'offre gratuite donne
 * 100 heures de calcul par mois. Interroger la base toutes les secondes la garderait éveillée
 * 24 h/24 (≈ 180 h). Ici, l'intervalle double à chaque tour vide jusqu'à `max` (10 min),
 * et repart tout de suite quand le serveur écrit quelque chose à traiter (`wake`).
 */
type Channel = 'outbox' | 'push';

const listeners = new Map<Channel, Set<() => void>>();

/** Signale qu'un travail vient d'être mis en file (la transaction n'est peut-être pas encore validée). */
export function wake(channel: Channel): void {
  for (const l of listeners.get(channel) ?? []) l();
}

export class AdaptivePoller {
  private delay: number;
  private timer?: NodeJS.Timeout;
  private stopped = false;
  private busy = false;
  private readonly unsubscribe: () => void;

  constructor(
    private readonly channel: Channel,
    private readonly run: () => Promise<number>,
    private readonly min: number,
    private readonly max: number,
    private readonly onError: (e: Error) => void = () => {},
  ) {
    this.delay = min;
    const l = () => this.wake();
    if (!listeners.has(channel)) listeners.set(channel, new Set());
    listeners.get(channel)!.add(l);
    this.unsubscribe = () => listeners.get(channel)?.delete(l);
  }

  /** Délai actuel avant la prochaine vérification (pour les tests). */
  get currentDelay(): number {
    return this.delay;
  }

  start(): void {
    this.schedule(0);
  }

  stop(): void {
    this.stopped = true;
    if (this.timer) clearTimeout(this.timer);
    this.unsubscribe();
  }

  /** Travail en vue : vérifier très vite, puis rester rapide quelques tours. */
  wake(): void {
    if (this.stopped) return;
    this.delay = this.min;
    this.schedule(Math.min(250, this.min));
  }

  /** Un tour : renvoie le délai choisi pour le suivant. Exposé pour les tests. */
  async tick(): Promise<number> {
    if (this.busy) return this.delay;
    this.busy = true;
    try {
      const done = await this.run();
      this.delay = done > 0 ? this.min : Math.min(this.delay * 2, this.max);
    } catch (e) {
      this.onError(e as Error);
      this.delay = Math.min(this.delay * 2, this.max);
    } finally {
      this.busy = false;
    }
    return this.delay;
  }

  private schedule(ms: number) {
    if (this.stopped) return;
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(async () => {
      await this.tick();
      this.schedule(this.delay);
    }, ms);
    this.timer.unref?.();
  }
}
