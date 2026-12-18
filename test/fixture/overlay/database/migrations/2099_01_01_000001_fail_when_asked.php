<?php

use Illuminate\Database\Migrations\Migration;

// Lets the tests make a migration fail on purpose.
return new class extends Migration
{
    public function up(): void
    {
        if (env('COMPAT_FAIL_MIGRATION')) {
            throw new RuntimeException('compat: this migration fails on purpose');
        }
    }

    public function down(): void {}
};
