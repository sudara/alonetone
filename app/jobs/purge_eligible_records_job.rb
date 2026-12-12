class PurgeEligibleRecordsJob < ApplicationJob
  queue_as :default

  # Permanently destroys records soft-deleted more than 60 days ago.
  # Normally run by system cron; the Devops panel triggers it on demand.
  def perform(users: true, assets: true, comments: true, limit: nil, dry_run: false)
    Rails.logger.info(
      "PurgeEligibleRecordsJob starting users=#{users} assets=#{assets} comments=#{comments} limit=#{limit.inspect} dry_run=#{dry_run}"
    )

    purged_users = users ? User.purge_destroyable(limit: limit, dry_run: dry_run) : 0
    purged_assets = assets ? Asset.purge_destroyable(limit: limit, dry_run: dry_run) : 0
    purged_comments = comments ? Comment.purge_destroyable(limit: limit, dry_run: dry_run) : 0

    Rails.logger.info(
      "PurgeEligibleRecordsJob finished users=#{purged_users} assets=#{purged_assets} comments=#{purged_comments} dry_run=#{dry_run}"
    )
  end
end
