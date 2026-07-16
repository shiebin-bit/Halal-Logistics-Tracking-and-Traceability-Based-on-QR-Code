<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\GeminiRoleAssistantService;
use App\Services\RoleAssistantContextService;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

class AiAssistantController extends Controller
{
    public function chat(
        Request $request,
        GeminiRoleAssistantService $assistant,
        RoleAssistantContextService $contextService
    ) {
        $incomingHistory = $request->input('history', []);
        if (is_array($incomingHistory) && count($incomingHistory) > 12) {
            $request->merge([
                'history' => array_slice($incomingHistory, -12),
            ]);
        }

        $validated = $request->validate([
            'role' => ['nullable', 'string', Rule::in(['processor', 'logistics', 'retailer'])],
            'screen' => ['required', 'string', 'max:80'],
            'prompt' => ['required', 'string', 'min:2', 'max:2000'],
            'context' => ['nullable', 'array'],
            'ui_draft' => ['nullable', 'array'],
            'active_entity' => ['nullable', 'array'],
            'active_entity.type' => ['nullable', 'string', Rule::in(['batch', 'route'])],
            'active_entity.id' => ['nullable', 'string', 'max:100'],
            'active_entity.batch_id' => ['nullable', 'string', 'max:100'],
            'history' => ['nullable', 'array'],
            'history.*.role' => ['required', 'string', Rule::in(['user', 'assistant'])],
            'history.*.content' => ['required', 'string', 'max:4000'],
        ]);

        $user = $request->user();

        abort_unless($user && in_array($user->role, ['processor', 'logistics', 'retailer'], true), 403);
        abort_unless(
            Str::startsWith((string) $validated['screen'], $user->role.'.'),
            422,
            'The assistant screen does not match the authenticated role.'
        );

        try {
            $authorizedContext = $contextService->buildFor(
                user: $user,
                screen: trim((string) $validated['screen']),
                prompt: trim((string) $validated['prompt']),
                activeEntity: $validated['active_entity'] ?? [],
                uiDraft: $validated['ui_draft'] ?? $validated['context'] ?? []
            );

            $response = $assistant->generateReply(
                user: $user,
                role: $user->role,
                screen: trim((string) $validated['screen']),
                prompt: trim((string) $validated['prompt']),
                context: $authorizedContext['context'],
                history: $validated['history'] ?? [],
                sources: $authorizedContext['sources'],
                refreshedAt: $authorizedContext['refreshed_at']
            );

            return response()->json($response);
        } catch (\InvalidArgumentException $exception) {
            return response()->json([
                'message' => $exception->getMessage(),
            ], 503);
        } catch (\Throwable $exception) {
            report($exception);

            return response()->json([
                'message' => 'The AI assistant is temporarily unavailable. Please try again shortly.',
            ], 502);
        }
    }
}
