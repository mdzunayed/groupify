import { ConflictException } from "@nestjs/common";

import type { DevelopmentIdentityService } from "../identity/development-identity.service";
import { AccountLifecycleStore, type LifecycleIdentity } from "./account-lifecycle-store";

type ProofService = Pick<DevelopmentIdentityService,
  "checkDeactivationChallenge" | "checkDeletionChallenge" | "finishDeactivation" | "checkRecoveryChallenge" | "finishRecovery" |
  "closeExpiredRecovery" | "completeAcceptedDeactivation">;

/** Internal sequence only. A public route also needs durable crash recovery,
 * response-loss handling and an approved erasure policy. */
export class AccountLifecycleCoordinator {
  constructor(private readonly identity: ProofService, private readonly store = new AccountLifecycleStore()) {}

  async confirmDeactivation(authorization: unknown, challengeId: unknown, code: unknown, sourceAddress = "internal") {
    const proof = await this.identity.checkDeactivationChallenge(authorization, challengeId, code, sourceAddress);
    const cycle = await this.store.beginDeactivation(proof);
    await this.identity.finishDeactivation(proof, cycle);
    await this.store.finalizeDeactivation(proof, cycle.cycleId);
    return cycle;
  }

  /** Internal deletion intent. The separate erasure job is created atomically
   * with SQL deactivation; no public route may claim completion yet. */
  async confirmDeletionRequest(authorization: unknown, challengeId: unknown, code: unknown, sourceAddress = "internal") {
    const proof = await this.identity.checkDeletionChallenge(authorization, challengeId, code, sourceAddress);
    const cycle = await this.store.beginDeactivation(proof, true);
    await this.identity.finishDeactivation(proof, cycle);
    await this.store.finalizeDeactivation(proof, cycle.cycleId);
    return cycle;
  }

  async reconcileDeactivation(identity: LifecycleIdentity, cycleId: string) {
    return this.store.reconcileDeactivation(identity, cycleId,
      (cycle) => this.identity.completeAcceptedDeactivation(identity.subject, cycle));
  }

  async confirmRecovery(challengeId: unknown, code: unknown, sourceAddress = "internal") {
    const proof = await this.identity.checkRecoveryChallenge(challengeId, code, sourceAddress);
    if (!proof.cycleId) throw new ConflictException("Recovery is unavailable");
    await this.store.beginRecovery(proof, proof.cycleId);
    const account = await this.identity.finishRecovery(proof);
    await this.store.finalizeRecovery(proof, proof.cycleId);
    return account;
  }

  /** Internal reconciliation entry point. A future worker can call this for
   * a cycle it reads from PostgreSQL after its fixed deadline. */
  async settleExpiredRecovery(identity: LifecycleIdentity, cycleId: string) {
    return this.store.settleExpiredRecovery(identity, cycleId,
      () => this.identity.closeExpiredRecovery(identity.subject, cycleId));
  }
}
