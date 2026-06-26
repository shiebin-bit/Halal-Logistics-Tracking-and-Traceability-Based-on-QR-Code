<?php

namespace Tests\Unit;

use App\Models\Batch;
use PHPUnit\Framework\TestCase;

class ExampleTest extends TestCase
{
    /**
     * A basic test example.
     */
    public function test_that_true_is_true(): void
    {
        $this->assertTrue(true);
    }

    public function test_cold_chain_temperature_alert_range_supports_frozen_products(): void
    {
        $batch = new Batch;

        $this->assertFalse($batch->isTemperatureAlert(-18.5));
        $this->assertFalse($batch->isTemperatureAlert(4));
        $this->assertTrue($batch->isTemperatureAlert(-26));
        $this->assertTrue($batch->isTemperatureAlert(5));
    }
}
