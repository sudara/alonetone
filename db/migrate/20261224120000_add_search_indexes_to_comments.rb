class AddSearchIndexesToComments < ActiveRecord::Migration[8.1]
  def change
    add_index :comments, :body, type: :fulltext, algorithm: :inplace
    add_index :comments, :remote_ip, algorithm: :inplace
  end
end
