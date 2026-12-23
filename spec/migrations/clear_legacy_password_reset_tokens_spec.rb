require "rails_helper"
require_relative "../../db/migrate/20261215130000_clear_legacy_password_reset_tokens"

RSpec.describe ClearLegacyPasswordResetTokens do
  it "unlocks previous logins while preserving signup, invitation and deleted accounts" do
    existing = users(:arthur)
    existing.reset_perishable_token!
    older = users(:joeblow)
    older.update_columns(current_login_at: 4.days.ago, perishable_token: "older_reset")
    deleted = users(:deleted_yesterday)
    deleted.update_columns(last_request_at: 4.days.ago, perishable_token: "deleted_reset")
    preserved = [users(:newly_approved), users(:not_activated), deleted]

    expect {
      subject.suppress_messages { subject.up }
    }.not_to change { preserved.map { |user| user.reload.perishable_token } }

    expect(existing.reload).to be_active
    expect(older.reload).to be_active
  end
end
