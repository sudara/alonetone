class AddLoginAndEmailIndexesToUsers < ActiveRecord::Migration[8.1]
  def up
    # The 2019 spam wave left soft-deleted spam accounts that share a login, and a unique index can't hold them.
    shared_logins = User.with_deleted.group(:login).having('COUNT(*) > 1').pluck(:login)
    User.only_deleted.where(is_spam: true, login: shared_logins).find_each(&:destroy!)

    # A waiting ALTER blocks every query on users, so fail fast if a long transaction holds the table.
    execute "SET SESSION lock_wait_timeout = 10"

    change_table :users, bulk: true do |t|
      t.index :login, unique: true
      t.index :email
    end
  end

  def down
    change_table :users, bulk: true do |t|
      t.remove_index :login
      t.remove_index :email
    end
  end
end
