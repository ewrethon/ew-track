import { Injectable, Logger } from '@nestjs/common';
import { SupabaseService } from '../../shared/services/supabase.service';

interface ExecutionResult {
  entityId: string;
  entityName: string;
  actionTaken: string;
  status: 'success' | 'error';
  errorMessage?: string;
}

@Injectable()
export class RuleNotifierService {
  private readonly logger = new Logger(RuleNotifierService.name);

  constructor(
    private readonly supabase: SupabaseService,
  ) {}

  async notify(
    ruleId: string,
    ruleName: string,
    workspaceId: string,
    results: ExecutionResult[],
    metricsSnapshots: Map<string, Record<string, number>>,
    ruleMetadata?: {
      targetEntity?: string;
      targetStatus?: string;
      evaluationPeriod?: string;
    },
  ): Promise<void> {
    await this.saveExecutionLogs(ruleId, workspaceId, results, metricsSnapshots);
  }

  private async saveExecutionLogs(
    ruleId: string, workspaceId: string,
    results: ExecutionResult[],
    metricsSnapshots: Map<string, Record<string, number>>,
  ): Promise<void> {
    if (results.length === 0) return;
    const rows = results.map((r) => ({
      rule_id: ruleId,
      workspace_id: workspaceId,
      entity_facebook_id: r.entityId,
      entity_name: r.entityName,
      action_taken: r.actionTaken,
      metrics_snapshot: metricsSnapshots.get(r.entityId) || {},
      status: r.status,
      error_message: r.errorMessage || null,
    }));
    const client = this.supabase.getClient();
    const { error } = await client.from('automation_rule_executions').insert(rows);
    if (error) this.logger.error(`Failed to save execution logs for rule ${ruleId}: ${error.message}`);
  }
}
