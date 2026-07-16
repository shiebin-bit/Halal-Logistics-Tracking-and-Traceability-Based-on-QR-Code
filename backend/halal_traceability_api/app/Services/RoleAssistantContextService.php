<?php

namespace App\Services;

use App\Models\Batch;
use App\Models\Checkpoint;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;
use Illuminate\Support\Str;

class RoleAssistantContextService
{
    private const MAX_RECORDS = 20;

    private const UI_DRAFT_KEYS = [
        'screen_state',
        'draft_batch',
        'checkpoint_form',
        'incident_workspace',
        'inspection',
        'batch_id',
        'scanned_batch_id',
        'product_type',
        'weight',
        'origin_farm',
        'processing_factory',
        'current_location',
        'certificate_authority',
        'certificate_no',
        'certificate_valid_until',
        'slaughter_date',
        'temperature',
        'temperature_input',
        'arrival_temperature',
        'location',
        'location_input',
        'notes',
        'notes_input',
        'has_live_location',
        'rejection_reason',
        'quality_checks',
        'packaging_intact',
        'temperature_check',
        'halal_cert_present',
        'quantity_match',
        'expiry_valid',
    ];

    public function __construct(
        private readonly RoleAssistantMonthlySummaryService $monthlySummaryService
    ) {}

    public function buildFor(
        User $user,
        string $screen,
        string $prompt,
        array $activeEntity = [],
        array $uiDraft = []
    ): array {
        $visibleQuery = $this->visibleBatchesQueryFor($user);
        $recentBatches = (clone $visibleQuery)
            ->latest('updated_at')
            ->limit(self::MAX_RECORDS)
            ->get();

        $activeBatchId = $this->resolveActiveBatchId($prompt, $activeEntity);
        $activeBatch = $activeBatchId === null
            ? null
            : (clone $visibleQuery)
                ->with([
                    'checkpoints' => fn ($query) => $query->latest('created_at')->limit(10),
                    'processor:id,name',
                    'currentHolder:id,name,role',
                    'driver:id,name',
                ])
                ->where('batch_id', $activeBatchId)
                ->first();

        $sources = [
            [
                'type' => 'screen',
                'label' => 'Current screen',
                'entity_id' => null,
            ],
            [
                'type' => 'workspace',
                'label' => Str::headline($user->role).' workspace',
                'entity_id' => null,
            ],
            [
                'type' => 'monthly_summary',
                'label' => 'This month',
                'entity_id' => null,
            ],
        ];

        if ($activeBatch) {
            $sources[] = [
                'type' => 'batch',
                'label' => 'Batch '.$activeBatch->batch_id,
                'entity_id' => $activeBatch->batch_id,
            ];
        }

        return [
            'context' => [
                'screen' => $screen,
                'role' => $user->role,
                'workspace' => [
                    'record_count' => (clone $visibleQuery)->count(),
                    'status_breakdown' => $this->statusBreakdown($visibleQuery),
                    'recent_records' => $this->mapBatches($recentBatches),
                ],
                'active_batch' => $activeBatch ? $this->mapActiveBatch($activeBatch) : null,
                'ui_draft' => $this->sanitizeUiDraft($uiDraft),
                'monthly_summary' => $this->monthlySummaryService->buildFor($user),
            ],
            'sources' => $sources,
            'refreshed_at' => now()->toIso8601String(),
        ];
    }

    private function visibleBatchesQueryFor(User $user): Builder
    {
        $query = Batch::query();

        return match ($user->role) {
            'processor' => $query->where('processor_id', $user->id),
            'logistics' => $query->where(function (Builder $builder) use ($user) {
                $builder->where('driver_id', $user->id)
                    ->orWhere('current_holder_id', $user->id);
            }),
            'retailer' => $this->retailerVisibleBatchesQuery($query, $user),
            default => $query->whereRaw('1 = 0'),
        };
    }

    private function retailerVisibleBatchesQuery(Builder $query, User $user): Builder
    {
        $searchTerms = $this->retailerSearchTerms($user);

        return $query->where(function (Builder $builder) use ($user, $searchTerms) {
            $builder->where('current_holder_id', $user->id);

            if ($searchTerms === []) {
                return;
            }

            $builder->orWhere(function (Builder $destinationQuery) use ($searchTerms) {
                foreach ($searchTerms as $term) {
                    $destinationQuery->orWhere('destination_address', 'LIKE', "%{$term}%");
                }
            });
        });
    }

    private function retailerSearchTerms(User $user): array
    {
        $profile = $user->retailerProfile;
        if (! $profile) {
            return [];
        }

        $excludedWords = [
            'outlet', 'store', 'jalan', 'road', 'street', 'lorong',
            'taman', 'bandar', 'blok', 'block', 'mall', 'plaza',
            'floor', 'level', 'suite', 'unit', 'lot',
        ];
        $terms = [];
        $storeName = trim((string) $profile->store_name);
        $outletAddress = trim((string) $profile->outlet_address);

        if ($storeName !== '') {
            $words = preg_split('/\s+/', $storeName) ?: [];
            $terms[] = count($words) >= 2 ? implode(' ', array_slice($words, 0, 2)) : $storeName;
        }

        if ($outletAddress !== '') {
            $terms[] = $outletAddress;
            $words = preg_split('/\s+/', str_replace([',', '.'], '', $outletAddress)) ?: [];
            foreach ($words as $word) {
                $word = trim($word);
                if (strlen($word) >= 5 && ! in_array(strtolower($word), $excludedWords, true)) {
                    $terms[] = $word;
                }
            }
        }

        return array_values(array_unique(array_filter($terms)));
    }

    private function resolveActiveBatchId(string $prompt, array $activeEntity): ?string
    {
        $candidate = trim((string) ($activeEntity['batch_id'] ?? $activeEntity['id'] ?? ''));
        if ($candidate !== '') {
            return Str::limit($candidate, 100, '');
        }

        if (preg_match('/\b(?=[A-Z0-9-]*\d)[A-Z][A-Z0-9]{0,9}(?:-[A-Z0-9]+)+\b/i', $prompt, $matches) === 1) {
            return strtoupper($matches[0]);
        }

        return null;
    }

    private function statusBreakdown(Builder $query): array
    {
        return (clone $query)
            ->selectRaw('status, COUNT(*) as aggregate')
            ->groupBy('status')
            ->pluck('aggregate', 'status')
            ->map(fn ($count) => (int) $count)
            ->all();
    }

    private function mapBatches(Collection $batches): array
    {
        return $batches->map(fn (Batch $batch) => [
            'batch_id' => $batch->batch_id,
            'product_type' => $batch->product_type,
            'status' => $batch->status,
            'current_location' => $batch->current_location,
            'destination_address' => $batch->destination_address,
            'estimated_arrival' => optional($batch->estimated_arrival)->toIso8601String(),
            'updated_at' => optional($batch->updated_at)->toIso8601String(),
        ])->values()->all();
    }

    private function mapActiveBatch(Batch $batch): array
    {
        return [
            'batch_id' => $batch->batch_id,
            'product_type' => $batch->product_type,
            'weight' => $batch->weight,
            'status' => $batch->status,
            'halal_status' => $batch->halal_status,
            'freshness_score' => $batch->freshness_score,
            'current_location' => $batch->current_location,
            'destination_address' => $batch->destination_address,
            'processor' => $batch->processor?->name,
            'current_holder' => $batch->currentHolder?->name,
            'driver' => $batch->driver?->name,
            'checkpoints' => $batch->checkpoints
                ->sortByDesc('created_at')
                ->take(10)
                ->map(fn (Checkpoint $checkpoint) => [
                    'location_name' => $checkpoint->location_name,
                    'temperature' => $checkpoint->temperature,
                    'action_type' => $checkpoint->action_type,
                    'notes' => $checkpoint->notes,
                    'created_at' => optional($checkpoint->created_at)->toIso8601String(),
                ])
                ->values()
                ->all(),
        ];
    }

    private function sanitizeUiDraft(array $uiDraft, int $depth = 0): array
    {
        if ($depth > 3) {
            return [];
        }

        $sanitized = [];
        foreach ($uiDraft as $key => $value) {
            if (! is_string($key) || ! in_array($key, self::UI_DRAFT_KEYS, true)) {
                continue;
            }

            if (is_array($value)) {
                $sanitized[$key] = $this->sanitizeUiDraft(array_slice($value, 0, 10, true), $depth + 1);

                continue;
            }

            if (is_bool($value) || is_numeric($value) || $value === null) {
                $sanitized[$key] = $value;

                continue;
            }

            if (is_string($value)) {
                $sanitized[$key] = Str::limit(trim($value), 500, '…');
            }
        }

        return $sanitized;
    }
}
