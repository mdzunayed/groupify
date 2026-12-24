import { Global, Injectable, Module, type OnModuleDestroy } from "@nestjs/common";

/** What changed on a ride. A signal is only a hint: the app refetches over HTTP, where every read checks its own access. */
export type RideTopic = "chat" | "locations" | "sos" | "speaker" | "ride";
export const rideTopics: readonly RideTopic[] = Object.freeze(["chat", "locations", "sos", "speaker", "ride"]);
export type RideSignalListener = (rideId: string, topics: readonly RideTopic[]) => void;

/**
 * Shortest gap between two hints of one topic on one ride. Location samples arrive from every sharing rider about every
 * 10 seconds, so without a gap a ride of twenty riders would make each phone refetch positions twice a second.
 */
const minimumGap: Readonly<Record<RideTopic, number>> = Object.freeze({ chat: 0, locations: 5000, sos: 0, speaker: 0, ride: 0 });

/**
 * In-process fan-out of ride change hints to the sockets that subscribed to a ride (ADR-082). One backend process is the
 * planned topology; several processes would publish these through Redis instead. Callers emit after their transaction
 * commits, so a hint never announces a change that could still roll back.
 */
@Injectable()
export class RideSignalsService implements OnModuleDestroy {
  private readonly listeners = new Map<string, Set<RideSignalListener>>();
  private readonly pending = new Map<string, Set<RideTopic>>();
  private readonly lastSent = new Map<string, number>();
  private readonly delayed = new Map<string, NodeJS.Timeout>();
  private flushScheduled = false;
  private stopped = false;

  constructor(private readonly now: () => number = Date.now) {}

  /** Hints that [topic] changed on [rideId]. Never throws: a hint that cannot be delivered is simply lost. */
  emit(ride: string, topic: RideTopic): void {
    const rideId = ride.toLowerCase();
    if (this.stopped || !this.listeners.has(rideId)) return;
    const key = `${rideId}:${topic}`;
    const gap = minimumGap[topic];
    const wait = gap === 0 ? 0 : (this.lastSent.get(key) ?? -Infinity) + gap - this.now();
    if (wait > 0) {
      if (!this.delayed.has(key)) {
        const timer = setTimeout(() => { this.delayed.delete(key); this.queue(rideId, topic); }, wait);
        timer.unref();
        this.delayed.set(key, timer);
      }
      return;
    }
    this.queue(rideId, topic);
  }

  /** Calls [listener] with the topics that changed on [rideId] until the returned function is called. */
  subscribe(ride: string, listener: RideSignalListener): () => void {
    const rideId = ride.toLowerCase();
    let set = this.listeners.get(rideId);
    if (!set) { set = new Set(); this.listeners.set(rideId, set); }
    set.add(listener);
    return () => {
      const current = this.listeners.get(rideId);
      if (!current) return;
      current.delete(listener);
      if (current.size === 0) this.forget(rideId);
    };
  }

  /** How many listeners a ride has. For checks. */
  listenerCount(rideId: string): number {
    return this.listeners.get(rideId.toLowerCase())?.size ?? 0;
  }

  private queue(rideId: string, topic: RideTopic) {
    if (this.stopped || !this.listeners.has(rideId)) return;
    let topics = this.pending.get(rideId);
    if (!topics) { topics = new Set(); this.pending.set(rideId, topics); }
    topics.add(topic);
    if (minimumGap[topic] > 0) this.lastSent.set(`${rideId}:${topic}`, this.now());
    if (this.flushScheduled) return;
    this.flushScheduled = true;
    // Several writes in one turn of the event loop become one hint.
    setImmediate(() => this.flush());
  }

  private flush() {
    this.flushScheduled = false;
    const batch = [...this.pending];
    this.pending.clear();
    for (const [rideId, topics] of batch) {
      const ordered = rideTopics.filter((topic) => topics.has(topic));
      for (const listener of [...(this.listeners.get(rideId) ?? [])]) {
        try { listener(rideId, ordered); } catch { /* One socket's failure never stops the others. */ }
      }
    }
  }

  private forget(rideId: string) {
    this.listeners.delete(rideId);
    this.pending.delete(rideId);
    for (const topic of rideTopics) {
      const key = `${rideId}:${topic}`;
      this.lastSent.delete(key);
      const timer = this.delayed.get(key);
      if (timer) { clearTimeout(timer); this.delayed.delete(key); }
    }
  }

  onModuleDestroy() {
    this.stopped = true;
    for (const timer of this.delayed.values()) clearTimeout(timer);
    this.delayed.clear();
    this.pending.clear();
    this.listeners.clear();
  }
}

/** Available everywhere, so ride, chat, tracking and PTT services can emit without importing the socket gateway. */
@Global()
@Module({ providers: [{ provide: RideSignalsService, useFactory: () => new RideSignalsService() }], exports: [RideSignalsService] })
export class RideSignalsModule {}
