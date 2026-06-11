# Large-volume, realistic test-data generator. SUPPLEMENTS the base seed:
# it first runs db/seeds.rb (idempotent — preserves the known logins
# admin/mod/member@quorum.test) and then layers on production-shaped volume.
#
#   bin/rails seed:large
#
# Tunables (ENV): SEED_ACCOUNTS SEED_CHANNELS SEED_MSG_TOTAL SEED_BATCH
#                 SEED_SCALE SEED_ATTACHMENTS SEED_FORCE SEED_RANDOM
# See db/seeds/large.rb for defaults and behaviour.
namespace :seed do
  desc "Generate a large, realistic, skewed dataset for performance testing (additive)"
  task large: :environment do
    # Ensure the known test logins exist before we layer bulk data on top.
    Rails.application.load_seed
    load Rails.root.join("db/seeds/large.rb")
  end
end
