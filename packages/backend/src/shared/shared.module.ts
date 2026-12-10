import { Global, Module } from '@nestjs/common';
import { SupabaseService } from './services/supabase.service';
import { EncryptionService } from './services/encryption.service';
import { CacheService } from './services/cache.service';

@Global()
@Module({
  providers: [SupabaseService, EncryptionService, CacheService],
  exports: [SupabaseService, EncryptionService, CacheService],
})
export class SharedModule {}
