import { workScheduler, WorkSchedulerExtensionAbility } from '@kit.BackgroundTasksKit';
import { JOB, Monitor } from '../services/Monitor';

export default class RefreshAbility extends WorkSchedulerExtensionAbility {
  private sequence: number = 0;

  onWorkStart(work: workScheduler.WorkInfo): void {
    if (work.workId !== JOB) return;
    this.check(++this.sequence);
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    if (work.workId === JOB) this.sequence++;
  }

  private async check(id: number): Promise<void> {
    try {
      const monitor = await Monitor.open(this.context);
      await monitor.background(() => id === this.sequence);
    } catch (error) {
      // A failed background check must never reuse an old reading.
    }
  }
}
