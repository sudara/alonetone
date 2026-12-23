class ClearLegacyPasswordResetTokens < ActiveRecord::Migration[8.1]
  def up
    # A previous authenticated visit distinguishes old reset requests from unclaimed accounts.
    execute <<~SQL
      UPDATE users SET perishable_token = NULL
      WHERE perishable_token IS NOT NULL AND deleted_at IS NULL
        AND (last_request_at IS NOT NULL OR current_login_at IS NOT NULL OR last_login_at IS NOT NULL)
    SQL
  end

  def down; end
end
