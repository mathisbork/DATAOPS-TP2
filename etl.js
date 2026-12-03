require('dotenv').config();
const axios = require('axios');
const mysql = require('mysql2/promise');

async function runETL() {
  let connection;

  try {
    // 1. EXTRACT : récupération des données brutes depuis l'API
    const response = await axios.get('https://jsonplaceholder.typicode.com/users');
    const rawUsers = response.data;

    // Connexion au serveur MySQL (accès aux deux bases)
    connection = await mysql.createConnection({
      host: process.env.DB_HOST,
      port: Number(process.env.DB_PORT) || 3307,
      user: process.env.DB_USER,
      password: process.env.DB_PASSWORD,
      allowPublicKeyRetrieval: true,
    });

    // 2. LOAD RAW : insertion idempotente des données brutes dans db_raw.raw_users
    const sqlRaw = `
      INSERT INTO db_raw.raw_users (id, payload)
      VALUES (?, ?)
      ON DUPLICATE KEY UPDATE
        payload = VALUES(payload),
        fetched_at = CURRENT_TIMESTAMP
    `;

    for (const user of rawUsers) {
      await connection.execute(sqlRaw, [user.id, JSON.stringify(user)]);
    }

    // 3. TRANSFORM : nettoyage des données
    const cleanedUsers = rawUsers.map((user) => ({
      id: user.id,
      name: user.name.trim(),
      email: user.email.trim().toLowerCase(),
      city: user.address?.city?.trim() || 'Inconnue',
    }));

    // 4. LOAD CLEAN : insertion idempotente des données traitées dans db_clean.users
    const sqlClean = `
      INSERT INTO db_clean.users (id, name, email, city)
      VALUES (?, ?, ?, ?)
      ON DUPLICATE KEY UPDATE
        name = VALUES(name),
        email = VALUES(email),
        city = VALUES(city)
    `;

    for (const user of cleanedUsers) {
      await connection.execute(sqlClean, [user.id, user.name, user.email, user.city]);
    }

    console.log(`ETL terminé : ${rawUsers.length} bruts (db_raw) et ${cleanedUsers.length} nettoyés (db_clean).`);
  } catch (error) {
    console.error("Erreur pendant l'ETL :", error.message);
    process.exitCode = 1;
  } finally {
    if (connection) {
      await connection.end();
    }
  }
}

runETL();