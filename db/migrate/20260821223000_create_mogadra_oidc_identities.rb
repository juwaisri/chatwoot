class CreateMogadraOidcIdentities < ActiveRecord::Migration[7.1]
  def change
    create_table :mogadra_oidc_identities do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :issuer, null: false
      t.string :subject, null: false
      t.string :email, null: false
      t.datetime :last_authenticated_at

      t.timestamps
    end

    add_index :mogadra_oidc_identities, [:issuer, :subject], unique: true,
                                                             name: 'index_mogadra_oidc_identities_on_issuer_subject'

    create_table :mogadra_oidc_sessions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :issuer, null: false
      t.string :sid, null: false
      t.datetime :last_authenticated_at, null: false

      t.timestamps
    end

    add_index :mogadra_oidc_sessions, [:issuer, :sid], unique: true,
                                                       name: 'index_mogadra_oidc_sessions_on_issuer_sid'
  end
end
