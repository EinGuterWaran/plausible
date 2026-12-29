// Plausible Plus: made-up first and last names per country, in Latin script.
// "Iwanow|Iwanowa" is a last name with a male and a female form.

type Names = { f: string; m: string; last: string }

const NAMES: Record<string, Names> = {
  german: {
    f: 'Anna Lena Laura Julia Lea Sophie Marie Hannah Emma Mia Clara Johanna Katharina Franziska Nina Sarah Paula Greta Ida Frieda',
    m: 'Lukas Jonas Leon Finn Paul Felix Maximilian Tim Jan Moritz Niklas Tobias Florian Simon Philipp Emil Anton Jakob Oskar Matthias',
    last: 'Müller Schmidt Schneider Fischer Weber Meyer Wagner Becker Hoffmann Schäfer Koch Bauer Richter Klein Wolf Neumann Schwarz Zimmermann Braun Krüger Hartmann Lange Werner Krause Lehmann'
  },
  austrian: {
    f: 'Anna Lena Sophie Marie Laura Valentina Magdalena Theresa Viktoria Elisabeth Johanna Katharina Miriam Eva',
    m: 'Lukas Tobias David Jakob Elias Maximilian Florian Sebastian Matthias Stefan Alexander Fabian Dominik Georg',
    last: 'Gruber Huber Bauer Wagner Pichler Steiner Moser Mayer Hofer Leitner Berger Fuchs Eder Fischer Schmid Winkler Schwarz Reiter Brunner Lang'
  },
  swiss: {
    f: 'Mia Lea Lara Nina Anja Céline Chiara Elena Livia Selina Seraina Noemi Sophie Alina',
    m: 'Noah Luca Leon Matteo Reto Urs Beat Nico Fabio Jan Marco Silvan Andrin Yannick',
    last: 'Meier Keller Müller Schmid Huber Frei Baumann Zimmermann Brunner Gerber Widmer Graf Moser Wyss Roth Suter Favre Rochat Bianchi Bernasconi'
  },
  dutch: {
    f: 'Emma Sophie Julia Sanne Lotte Anouk Fleur Femke Iris Lieke Eva Noor Maud Roos',
    m: 'Daan Sem Lars Bram Thijs Jesse Ruben Sven Luuk Niels Stijn Joris Pieter Tim',
    last: 'de_Jong Jansen de_Vries van_den_Berg Bakker van_Dijk Visser Smit Meijer de_Boer Mulder de_Groot Bos Vos Peters Hendriks van_Leeuwen Dekker'
  },
  belgian: {
    f: 'Emma Louise Marie Lotte Elise Camille Charlotte Julie Manon Femke Noor Juliette',
    m: 'Arthur Noah Louis Jules Lucas Wout Maxime Mathis Thibault Pieter Seppe Victor',
    last: 'Peeters Janssens Maes Jacobs Mertens Willems Claes Goossens Wouters Dubois Lambert Dupont Leroy Martens Lemmens Simon'
  },
  french: {
    f: 'Camille Léa Manon Chloé Emma Inès Juliette Louise Alice Charlotte Clara Élise Margaux Zoé Amélie Pauline',
    m: 'Lucas Hugo Théo Louis Jules Gabriel Arthur Nathan Antoine Maxime Clément Baptiste Julien Romain Mathieu Paul',
    last: 'Martin Bernard Dubois Thomas Robert Richard Petit Durand Leroy Moreau Laurent Lefebvre Michel Garnier Roux Fournier Girard Bonnet Dupont Lambert Fontaine Rousseau'
  },
  british: {
    f: 'Olivia Amelia Isla Emily Grace Freya Poppy Charlotte Lucy Alice Evie Sophie Hannah Megan Eleanor Jessica',
    m: 'Oliver George Harry Jack Arthur Thomas Oscar Henry James William Alfie Callum Ewan Rhys Daniel Edward',
    last: 'Smith Jones Taylor Brown Williams Wilson Davies Evans Roberts Walker Wright Robinson Thompson Hughes Edwards Green Hall Wood Clarke Turner Hill Cooper Ward Bennett'
  },
  irish: {
    f: 'Aoife Ciara Niamh Saoirse Sinéad Emma Grace Róisín Orla Maeve Clodagh Fiadh',
    m: 'Conor Seán Cillian Oisín Liam Patrick Darragh Eoin Fionn Cian Declan Brendan',
    last: "Murphy Kelly O'Sullivan Walsh O'Brien Byrne Ryan O'Connor O'Neill Doyle McCarthy Gallagher Doherty Kennedy Lynch Murray Quinn Moore"
  },
  american: {
    f: 'Emily Madison Olivia Ava Sophia Abigail Chloe Harper Hannah Grace Natalie Zoe Brooke Ashley Jasmine Lily Maya Audrey',
    m: 'Michael Jacob Ethan Noah Mason Logan Tyler Ryan Brandon Austin Caleb Jordan Dylan Nathan Marcus Andrew Joshua Wyatt',
    last: 'Johnson Williams Miller Davis Garcia Rodriguez Wilson Anderson Thomas Taylor Moore Jackson Martin Lee Thompson White Harris Clark Lewis Robinson Walker Young Allen King Nguyen'
  },
  spanish: {
    f: 'Lucía Sofía María Paula Carmen Elena Marta Laura Sara Alba Irene Claudia Cristina Nuria Rocío Inés',
    m: 'Hugo Mateo Pablo Alejandro Daniel Álvaro Adrián David Javier Diego Sergio Carlos Jorge Miguel Iván Rubén',
    last: 'García Fernández González Rodríguez López Martínez Sánchez Pérez Gómez Martín Jiménez Ruiz Hernández Díaz Moreno Muñoz Álvarez Romero Alonso Navarro Torres Domínguez'
  },
  latin: {
    f: 'Valentina Camila Mariana Daniela Sofía Isabella Gabriela Fernanda Ximena Luciana Antonella Renata Catalina Andrea Paola Carolina',
    m: 'Santiago Sebastián Matías Nicolás Emiliano Joaquín Diego Andrés Felipe Tomás Rodrigo Luis José Juan Ricardo Fernando',
    last: 'Hernández García Martínez López González Rodríguez Pérez Sánchez Ramírez Flores Rivera Gómez Díaz Reyes Morales Cruz Ortiz Gutiérrez Castillo Rojas Vargas Mendoza Silva Herrera'
  },
  portuguese: {
    f: 'Maria Beatriz Mariana Inês Leonor Matilde Carolina Ana Sofia Rita Joana Catarina',
    m: 'João Francisco Tiago Miguel Afonso Duarte Pedro Gonçalo Diogo Rui Tomás André',
    last: 'Silva Santos Ferreira Pereira Oliveira Costa Rodrigues Martins Sousa Fernandes Gonçalves Gomes Lopes Marques Almeida Ribeiro Pinto Carvalho'
  },
  brazilian: {
    f: 'Ana Júlia Beatriz Larissa Camila Letícia Gabriela Mariana Fernanda Isabela Bruna Amanda Rafaela Luana Bianca',
    m: 'Gabriel Lucas Matheus Pedro Guilherme Rafael Felipe Gustavo João Bruno Thiago Leonardo Vinícius Caio Eduardo',
    last: 'Silva Santos Oliveira Souza Lima Pereira Ferreira Costa Rodrigues Almeida Nascimento Alves Carvalho Araújo Ribeiro Barbosa Rocha Dias Moreira Cardoso'
  },
  italian: {
    f: 'Giulia Sofia Aurora Alice Martina Chiara Francesca Giorgia Elena Sara Beatrice Federica Ilaria Valentina',
    m: 'Leonardo Francesco Alessandro Lorenzo Matteo Andrea Gabriele Riccardo Tommaso Davide Marco Luca Simone Federico',
    last: 'Rossi Russo Ferrari Esposito Bianchi Romano Colombo Ricci Marino Greco Bruno Gallo Conti De_Luca Costa Giordano Mancini Rizzo Lombardi Moretti'
  },
  polish: {
    f: 'Zuzanna Julia Maja Hanna Lena Alicja Oliwia Aleksandra Natalia Wiktoria Katarzyna Agnieszka Magdalena Karolina',
    m: 'Antoni Jakub Jan Szymon Filip Kacper Aleksander Mateusz Michał Piotr Tomasz Paweł Marcin Bartosz',
    last: 'Nowak Kowalski|Kowalska Wiśniewski|Wiśniewska Wójcik Kowalczyk Kamiński|Kamińska Lewandowski|Lewandowska Zieliński|Zielińska Szymański|Szymańska Woźniak Dąbrowski|Dąbrowska Mazur Krawczyk Piotrowski|Piotrowska Grabowski|Grabowska Pawlak'
  },
  czech: {
    f: 'Tereza Eliška Adéla Anna Natálie Karolína Kristýna Lucie Barbora Veronika Markéta Klára',
    m: 'Jakub Jan Tomáš Adam Matěj Vojtěch Ondřej Filip Lukáš David Petr Martin',
    last: 'Novák|Nováková Svoboda|Svobodová Novotný|Novotná Dvořák|Dvořáková Černý|Černá Procházka|Procházková Kučera|Kučerová Veselý|Veselá Horák|Horáková Němec|Němcová Marek|Marková Král|Králová'
  },
  hungarian: {
    f: 'Hanna Anna Zoé Léna Luca Emma Boglárka Lili Nóra Eszter Réka Zsófia',
    m: 'Bence Máté Levente Dominik Ádám Dániel Balázs Gergő Tamás Péter Zoltán Gábor',
    last: 'Nagy Kovács Tóth Szabó Horváth Varga Kiss Molnár Németh Farkas Balogh Papp Takács Juhász Lakatos Simon'
  },
  romanian: {
    f: 'Maria Andreea Ioana Elena Alexandra Ana Cristina Mihaela Diana Raluca Bianca Teodora',
    m: 'Andrei Alexandru Mihai Ștefan Cristian Ionuț Gabriel Vlad Radu Bogdan Matei Răzvan',
    last: 'Popa Popescu Ionescu Radu Dumitru Stan Stoica Gheorghe Matei Ciobanu Rusu Marin Constantin Munteanu Dobre Barbu'
  },
  bulgarian: {
    f: 'Maria Elena Viktoria Gabriela Aleksandra Desislava Raya Nikol Kalina Yoana',
    m: 'Georgi Ivan Dimitar Nikolay Aleksandar Martin Kaloyan Stefan Viktor Boris',
    last: 'Ivanov|Ivanova Georgiev|Georgieva Dimitrov|Dimitrova Petrov|Petrova Nikolov|Nikolova Todorov|Todorova Stoyanov|Stoyanova Angelov|Angelova Iliev|Ilieva Kolev|Koleva'
  },
  greek: {
    f: 'Maria Eleni Katerina Vasiliki Sofia Dimitra Ioanna Anna Christina Despina Danai Myrto',
    m: 'Giorgos Dimitris Kostas Giannis Nikos Panagiotis Christos Vasilis Alexandros Thanasis Stavros Petros',
    last: 'Papadopoulos|Papadopoulou Vlachos|Vlachou Angelopoulos|Angelopoulou Nikolaidis|Nikolaidou Georgiou Petridis|Petridou Economou Karagiannis|Karagianni Makris|Makri Dimitriou Pappas|Pappa'
  },
  balkan: {
    f: 'Ana Marija Milica Jelena Petra Ivana Lucija Teodora Katarina Mia Sara Tamara Nina Jovana',
    m: 'Luka Marko Nikola Ivan Stefan Filip David Petar Miloš Aleksandar Matej Josip Vuk Dejan',
    last: 'Horvat Jovanović Petrović Nikolić Marković Đorđević Kovačević Babić Marić Novak Stojanović Ilić Jurić Pavlović Knežević Popović Matić Vidović'
  },
  albanian: {
    f: 'Elira Arta Blerta Drita Erjona Era Besa Ana Teuta Vesa',
    m: 'Arben Dritan Ilir Besnik Luan Erion Gent Altin Endrit Fatos',
    last: 'Hoxha Shehu Krasniqi Gashi Berisha Dervishi Kola Prifti Leka Morina Bajrami Rama'
  },
  ukrainian: {
    f: 'Olena Anastasiia Sofiia Kateryna Yuliia Daryna Oksana Iryna Mariia Viktoriia Solomiia Polina',
    m: 'Oleksandr Dmytro Andrii Maksym Artem Bohdan Taras Mykola Ivan Serhii Yurii Denys',
    last: 'Melnyk Shevchenko Boiko Kovalenko Bondarenko Tkachenko Kravchenko Oliinyk Lysenko Marchenko Rudenko Savchenko Petrenko Moroz Kovalchuk Polishchuk'
  },
  russian: {
    f: 'Anastasia Maria Daria Anna Ekaterina Polina Alina Olga Ksenia Natalia Yulia Vera',
    m: 'Alexander Dmitry Maxim Ivan Artem Mikhail Nikita Andrey Sergey Alexey Ilya Kirill',
    last: 'Ivanov|Ivanova Smirnov|Smirnova Kuznetsov|Kuznetsova Popov|Popova Sokolov|Sokolova Lebedev|Lebedeva Kozlov|Kozlova Novikov|Novikova Morozov|Morozova Volkov|Volkova Pavlov|Pavlova Orlov|Orlova Zaitsev|Zaitseva'
  },
  caucasian: {
    f: 'Nino Ana Mariam Tamar Leyla Aysel Ani Lilit Salome Nana',
    m: 'Giorgi Luka Davit Levan Tural Elvin Tigran Aram Irakli Narek',
    last: 'Beridze Kapanadze Gelashvili Lomidze Mammadov|Mammadova Aliyev|Aliyeva Huseynov|Huseynova Petrosyan Sargsyan Hakobyan Grigoryan Giorgadze'
  },
  central_asian: {
    f: 'Aigerim Dana Aruzhan Madina Nilufar Gulnora Zarina Dilnoza Aizada Kamila',
    m: 'Nursultan Arman Timur Daniyar Bekzod Jasur Rustam Aibek Sanzhar Otabek',
    last: 'Akhmetov|Akhmetova Omarov|Omarova Karimov|Karimova Rakhimov|Rakhimova Yusupov|Yusupova Suleimenov|Suleimenova Ismailov|Ismailova Nurmatov|Nurmatova Saidov|Saidova'
  },
  turkish: {
    f: 'Zeynep Elif Defne Ayşe Fatma Merve Büşra Esra Ece Selin Derya İrem Nehir Buse',
    m: 'Yusuf Mustafa Emre Mehmet Ahmet Can Burak Kerem Murat Eren Ömer Hakan Deniz Onur',
    last: 'Yılmaz Kaya Demir Çelik Şahin Yıldız Yıldırım Öztürk Aydın Özdemir Arslan Doğan Kılıç Aslan Çetin Kara Koç Kurt Şimşek Polat'
  },
  swedish: {
    f: 'Alice Maja Elsa Astrid Ebba Wilma Linnéa Freja Ida Saga Klara Emma',
    m: 'Lucas Liam William Elias Hugo Oscar Axel Erik Gustav Viktor Anton Nils',
    last: 'Andersson Johansson Karlsson Nilsson Eriksson Larsson Olsson Persson Svensson Gustafsson Lindberg Lindström Berg Holm Sandberg'
  },
  norwegian: {
    f: 'Nora Emma Ingrid Sofie Ella Maja Solveig Thea Hedda Frida Marte Silje',
    m: 'Jakob Emil Noah Oliver Magnus Henrik Lars Sander Kristian Håkon Sindre Eirik',
    last: 'Hansen Johansen Olsen Larsen Andersen Pedersen Nilsen Kristiansen Jensen Berg Haugen Hagen Bakken Solberg Moen'
  },
  danish: {
    f: 'Ida Emma Freja Clara Anna Sofie Laura Mathilde Caroline Karla Signe Astrid',
    m: 'William Noah Oscar Lucas Emil Magnus Frederik Mikkel Rasmus Mads Anders Søren',
    last: 'Nielsen Jensen Hansen Pedersen Andersen Christensen Larsen Sørensen Rasmussen Jørgensen Petersen Madsen Kristensen Olsen Møller'
  },
  finnish: {
    f: 'Aino Helmi Venla Emma Sofia Ella Aada Sanna Laura Noora Iida Kaisa',
    m: 'Eino Leo Elias Onni Mikko Juho Ville Antti Jussi Lauri Aleksi Eero',
    last: 'Korhonen Virtanen Mäkinen Nieminen Mäkelä Hämäläinen Laine Heikkinen Koskinen Järvinen Lehtonen Saarinen Salminen Niemi'
  },
  icelandic: {
    f: 'Guðrún Anna Katrín Sigríður Kristín Helga Freyja Birta',
    m: 'Jón Sigurður Gunnar Ólafur Einar Aron Bjarki Arnar',
    last: 'Jónsson|Jónsdóttir Sigurðsson|Sigurðardóttir Gunnarsson|Gunnarsdóttir Einarsson|Einarsdóttir Ólafsson|Ólafsdóttir Magnússon|Magnúsdóttir'
  },
  baltic: {
    f: 'Emilija Austėja Ugnė Anna Liis Kadri Laura Elīna Līga Ieva',
    m: 'Lukas Matas Jonas Mantas Rasmus Karl Markus Jānis Edgars Tomas',
    last: 'Kazlauskas|Kazlauskienė Petrauskas|Petrauskienė Bērziņš|Bērziņa Kalniņš|Kalniņa Ozols|Ozola Tamm Saar Sepp Mägi Kask'
  },
  indian: {
    f: 'Priya Ananya Aisha Kavya Divya Pooja Neha Shreya Riya Meera Lakshmi Sneha Isha Nisha Anjali Deepika',
    m: 'Arjun Rahul Rohan Vikram Aditya Karthik Amit Sanjay Suresh Ravi Nikhil Varun Pranav Ankit Manish Harish',
    last: 'Sharma Patel Singh Kumar Gupta Reddy Nair Iyer Rao Verma Joshi Mehta Das Mishra Agarwal Chopra Banerjee Pillai Menon Desai Kulkarni Shetty'
  },
  pakistani: {
    f: 'Ayesha Fatima Zainab Maryam Hira Sana Mahnoor Iqra Amna Sadia Noor Rabia',
    m: 'Ali Ahmed Hassan Usman Bilal Hamza Omar Zain Imran Faisal Saad Asad',
    last: 'Khan Ahmed Malik Hussain Butt Sheikh Qureshi Chaudhry Raza Siddiqui Mirza Javed Iqbal Akhtar Shah'
  },
  bangladeshi: {
    f: 'Nusrat Farhana Sadia Tasnim Jannatul Sumaiya Ayesha Mim Rumana Sharmin',
    m: 'Rakib Tanvir Arif Shakil Mehedi Sabbir Imran Nayeem Fahim Rafi',
    last: 'Rahman Islam Hossain Ahmed Khan Chowdhury Akter Das Alam Karim Sarkar Miah'
  },
  sri_lankan: {
    f: 'Sanduni Dilini Nethmi Kavindi Thilini Hiruni Abirami Shalini',
    m: 'Kasun Nuwan Tharindu Dinesh Chamara Lahiru Kavin Pradeep',
    last: 'Perera Fernando Silva Jayasinghe Bandara Wickramasinghe Dissanayake Rajapaksha Gunawardena Selvarajah Sivakumar'
  },
  nepali: {
    f: 'Sita Anjana Prakriti Sabina Asmita Puja Sushmita Binita',
    m: 'Bishal Suman Prakash Sagar Nabin Roshan Dipesh Anil',
    last: 'Shrestha Tamang Gurung Thapa Adhikari Karki Rai Magar Poudel Bhandari Sherpa'
  },
  chinese: {
    f: 'Mei Li Xiaoyan Fang Jing Yan Ling Xinyi Yuting Na Hui Qian Lan Yue Jia',
    m: 'Wei Jun Hao Ming Lei Tao Jian Bo Qiang Yichen Zihan Peng Kai Long Feng',
    last: 'Wang Li Zhang Liu Chen Yang Huang Zhao Wu Zhou Xu Sun Ma Zhu Hu Guo He Lin Gao Luo'
  },
  hong_kong: {
    f: 'Wing Ka-yan Hiu-tung Mei-ling Sze-wing Yan-yan Karen Joyce Vivian Carmen',
    m: 'Chi-ming Ka-ho Wai-man Tsz-hin Ho-yin Kevin Jason Alex Eric Raymond',
    last: 'Chan Wong Lee Cheung Lau Leung Ho Ng Lam Kwok Yip Tang Tsang Cheng Mak'
  },
  taiwanese: {
    f: 'Yi-chun Shu-fen Mei-ling Ya-ting Chia-ling Hsin-yi Pei-shan Yu-han',
    m: 'Chih-ming Chun-chieh Chia-hao Wei-ting Kuan-yu Cheng-han Po-wei Tzu-hao',
    last: 'Chen Lin Huang Chang Lee Wang Wu Liu Tsai Yang Hsu Cheng Hsieh Kuo'
  },
  singaporean: {
    f: 'Hui_Min Xin_Yi Jia_Hui Siti Nurul Priya Rachel Michelle Cheryl Kavitha Wei_Ling Amanda',
    m: 'Wei_Jie Jun_Hao Zhi_Hao Muhammad Arjun Daniel Marcus Ryan Kai_Wen Hafiz Jeremy Benjamin',
    last: 'Tan Lim Lee Ng Ong Wong Goh Chua Chan Koh Teo Ang Yeo Tay Ho Low Sim Chong'
  },
  malaysian: {
    f: 'Nur_Aisyah Siti Farah Aina Mei_Ling Amira Nadia Hui_Wen Priya Izzati',
    m: 'Muhammad Ahmad Haziq Amir Faiz Wei_Han Danish Syafiq Kumar Jia_Wei',
    last: 'Abdullah Ismail Rahman Hassan Ibrahim Tan Lim Wong Lee Yusof Othman Aziz Krishnan Chong'
  },
  indonesian: {
    f: 'Putri Dewi Siti Ayu Rina Indah Sari Nadia Fitri Wulan Maya Ratna',
    m: 'Budi Agus Andi Rizky Dimas Eko Bayu Fajar Adi Hendra Yoga Rama',
    last: 'Santoso Wijaya Saputra Pratama Hidayat Setiawan Nugroho Kusuma Susanto Wibowo Siregar Lestari Permana Gunawan Halim'
  },
  thai: {
    f: 'Siriporn Kanya Malee Ploy Suda Nattaya Pim Waraporn Anong Chanida',
    m: 'Somchai Anan Kittisak Nattapong Thanawat Prasert Chai Supachai Wichai Arthit',
    last: 'Saetang Srisuk Chaiyasit Suwan Boonmee Wongsa Rattanaporn Thongchai Charoen Sukjai Phromma Kaewkla'
  },
  vietnamese: {
    f: 'Linh Hoa Lan Mai Trang Huong Thao Ngoc Anh Phuong Vy Nhung',
    m: 'Minh Tuan Duc Hung Nam Long Khoa Quan Dung Huy Bao Phuc',
    last: 'Nguyen Tran Le Pham Hoang Phan Vu Dang Bui Do Ho Ngo Duong Ly'
  },
  southeast_asian: {
    f: 'Sokha Bopha Chanthou Khin Aye Thida Su Noy Dara Mya',
    m: 'Sokhom Vannak Rithy Aung Kyaw Zaw Min Somphone Visal Thura',
    last: 'Sok Chea Kim Heng Win Htun Oo Naing Phommachanh Keo Lwin Chan'
  },
  filipino: {
    f: 'Maria Angel Jasmine Kristine Joy Althea Nicole Andrea Camille Princess Bea Rosa',
    m: 'Jose Mark John Joshua Christian Angelo Paolo Miguel Jerome Carlo Rafael Gabriel',
    last: 'Santos Reyes Cruz Bautista Ocampo Garcia Mendoza Torres Castillo Flores Villanueva Ramos Aquino Navarro Salazar Mercado'
  },
  korean: {
    f: 'Ji-woo Seo-yeon Min-ji Ha-eun Soo-jin Ye-jin Yu-na Eun-ji Ji-min Hye-jin Da-eun So-yeon',
    m: 'Min-jun Seo-jun Ji-hoon Do-yun Hyun-woo Joon-ho Sung-min Tae-hyun Jae-won Dong-hyun Woo-jin Young-ho',
    last: 'Kim Lee Park Choi Jung Kang Cho Yoon Jang Lim Han Shin Seo Kwon Hwang Song'
  },
  japanese: {
    f: 'Yui Hina Sakura Aoi Yuki Haruka Misaki Akari Rin Mio Nanami Ayumi Keiko Emi',
    m: 'Haruto Yuto Sota Ren Takumi Kenta Daiki Hiroshi Kaito Ryo Shota Kenji Naoki Yamato',
    last: 'Sato Suzuki Takahashi Tanaka Watanabe Ito Yamamoto Nakamura Kobayashi Kato Yoshida Yamada Sasaki Matsumoto Inoue Kimura Hayashi Shimizu Mori'
  },
  mongolian: {
    f: 'Oyunchimeg Sarnai Nomin Solongo Altantsetseg Khulan',
    m: 'Bat-Erdene Temuulen Ganbold Tuguldur Munkhbat Bilguun',
    last: 'Batbayar Ganbaatar Erdene Dorj Enkhbold Tseren Purev Bold'
  },
  persian: {
    f: 'Zahra Sara Maryam Nazanin Leila Parisa Shirin Niloufar Mina Yasaman',
    m: 'Reza Ali Mehdi Hossein Amir Arash Navid Farhad Behzad Kian',
    last: 'Ahmadi Hosseini Mohammadi Rezaei Karimi Moradi Jafari Rahimi Sadeghi Akbari Tehrani Kazemi'
  },
  arab: {
    f: 'Fatima Aisha Maryam Layla Noor Sara Hana Yasmin Salma Rania Dina Lina Reem Huda',
    m: 'Mohammed Ahmed Omar Khalid Youssef Ali Hassan Abdullah Ibrahim Tariq Karim Sami Faisal Rami',
    last: 'Al-Farsi Haddad Khalil Mansour Al-Harbi Nasser Saleh Al-Amin Hamdan Darwish Al-Najjar Qasim Farouk Aziz Al-Rashid Saad Khoury Ibrahim'
  },
  maghrebi: {
    f: 'Fatima_Zahra Khadija Imane Salma Yasmine Amina Nour Meriem Sanaa Ines',
    m: 'Mohamed Youssef Mehdi Amine Hamza Anas Karim Rachid Bilal Sofiane',
    last: 'Benali El_Amrani Bennani Alaoui Belkacem Haddad Trabelsi Cherif Mansouri Idrissi Ziani Bouzid Saidi Berrada'
  },
  israeli: {
    f: 'Noa Tamar Maya Yael Shira Talia Adi Michal Avigail Rotem',
    m: 'Noam Itai Daniel Yonatan Omer Ariel Eitan Amit Guy Uri',
    last: 'Cohen Levi Mizrahi Peretz Biton Dahan Avraham Friedman Katz Shapira Golan Azoulay'
  },
  nigerian: {
    f: 'Chioma Ngozi Adaeze Funke Aisha Blessing Yetunde Amara Temitope Zainab Ifeoma Folake',
    m: 'Chinedu Emeka Oluwaseun Tunde Ibrahim Segun Musa Obinna Femi Kelechi Uche Babatunde',
    last: 'Okafor Adeyemi Okonkwo Balogun Eze Bello Adebayo Nwosu Ogunleye Abubakar Obi Lawal Olawale Chukwu Mohammed Ojo'
  },
  ghanaian: {
    f: 'Akosua Ama Abena Efua Adwoa Esi Afia Yaa Akua Gifty',
    m: 'Kwame Kofi Kwaku Yaw Kojo Kwabena Kwesi Nana Emmanuel Ebenezer',
    last: 'Mensah Owusu Asante Boateng Osei Agyeman Appiah Amoah Addo Ofori Acheampong Tetteh'
  },
  west_african: {
    f: 'Aminata Fatou Awa Mariama Aïssatou Khady Adjoua Kadiatou Rokia Bintou',
    m: 'Mamadou Ousmane Moussa Ibrahima Cheikh Amadou Abdoulaye Sékou Boubacar Koffi',
    last: 'Diallo Traoré Diop Ndiaye Koné Touré Sow Coulibaly Fall Ba Camara Keita Cissé Kouassi'
  },
  east_african: {
    f: 'Wanjiru Akinyi Njeri Achieng Neema Grace Faith Mercy Amina Joyce Wambui Zawadi',
    m: 'Kamau Otieno Juma Brian Kevin Mwangi Kipchoge Baraka Ochieng Daudi Samuel Emmanuel',
    last: 'Mwangi Otieno Kamau Ochieng Kariuki Njoroge Wafula Kiprop Mushi Okello Mugisha Mutua Kimani Odhiambo'
  },
  ethiopian: {
    f: 'Hanna Selam Tigist Bethlehem Meron Eden Rahel Helen',
    m: 'Abebe Dawit Yonas Samuel Bereket Henok Tewodros Kaleb',
    last: 'Tadesse Bekele Tesfaye Haile Alemu Girma Mekonnen Assefa Kebede Desta Worku'
  },
  south_african: {
    f: 'Thandi Lerato Nomsa Zanele Naledi Ayanda Anika Chantel Kayla Palesa',
    m: 'Sipho Thabo Bongani Lwazi Johan Pieter Tshepo Ruan Mandla Kagiso',
    last: 'Nkosi Dlamini Mokoena van_der_Merwe Botha Ndlovu Khumalo Naidoo Pretorius Mahlangu Molefe Venter Govender Zulu'
  },
  southern_african: {
    f: 'Tendai Chipo Rudo Thandiwe Mutale Chanda Natasha Grace Rosa Celeste',
    m: 'Tatenda Tinashe Farai Blessing Mwila Kondwani Takudzwa Joseph João Kabelo',
    last: 'Moyo Ncube Sibanda Banda Phiri Mwale Dube Zulu Tembo Chirwa dos_Santos Mutasa'
  }
}

const COUNTRIES: Record<string, string> = {
  german: 'DE LI',
  austrian: 'AT',
  swiss: 'CH',
  dutch: 'NL SR',
  belgian: 'BE LU',
  french: 'FR MC RE GP MQ GF NC PF',
  british: 'GB IM JE GG GI MT',
  irish: 'IE',
  american: 'US CA AU NZ JM TT BB BS BM PR GU',
  spanish: 'ES AD',
  latin: 'MX AR CO CL PE VE EC BO PY UY CR PA GT HN SV NI DO CU',
  portuguese: 'PT CV',
  brazilian: 'BR',
  italian: 'IT SM VA',
  polish: 'PL',
  czech: 'CZ SK',
  hungarian: 'HU',
  romanian: 'RO MD',
  bulgarian: 'BG MK',
  greek: 'GR CY',
  balkan: 'RS HR BA SI ME',
  albanian: 'AL XK',
  ukrainian: 'UA',
  russian: 'RU BY',
  caucasian: 'GE AM AZ',
  central_asian: 'KZ UZ KG TJ TM',
  turkish: 'TR',
  swedish: 'SE',
  norwegian: 'NO',
  danish: 'DK GL FO',
  finnish: 'FI',
  icelandic: 'IS',
  baltic: 'EE LV LT',
  indian: 'IN MU FJ BT',
  pakistani: 'PK AF',
  bangladeshi: 'BD MV',
  sri_lankan: 'LK',
  nepali: 'NP',
  chinese: 'CN',
  hong_kong: 'HK MO',
  taiwanese: 'TW',
  singaporean: 'SG',
  malaysian: 'MY BN',
  indonesian: 'ID TL',
  thai: 'TH',
  vietnamese: 'VN',
  southeast_asian: 'KH MM LA',
  filipino: 'PH',
  korean: 'KR KP',
  japanese: 'JP',
  mongolian: 'MN',
  persian: 'IR',
  arab: 'SA AE QA KW BH OM YE IQ SY LB JO PS EG SD LY',
  maghrebi: 'MA DZ TN MR EH',
  israeli: 'IL',
  nigerian: 'NG',
  ghanaian: 'GH LR SL GM',
  west_african: 'SN CI ML GN BF BJ TG NE CM GA CG CD TD CF GW MG',
  east_african: 'KE TZ UG RW BI SS',
  ethiopian: 'ET ER DJ SO',
  south_african: 'ZA LS SZ',
  southern_african: 'ZW ZM MW MZ BW NA AO'
}

const GROUP_OF_COUNTRY: Record<string, string> = {}
for (const [group, countries] of Object.entries(COUNTRIES)) {
  for (const code of countries.split(' ')) GROUP_OF_COUNTRY[code] = group
}

const lists = new Map<string, string[]>()
function pick(words: string, number: number) {
  let list = lists.get(words)
  if (!list) {
    list = words.split(' ')
    lists.set(words, list)
  }
  return list[number % list.length].replace(/_/g, ' ')
}

/** `numbers` are independent hashes for the first and the last name. */
export function randomName(
  countryCode: string | null | undefined,
  gender: 'f' | 'm',
  numbers: [number, number]
) {
  const group = GROUP_OF_COUNTRY[countryCode ?? ''] ?? 'british'
  const names = NAMES[group]
  const [male, female] = pick(names.last, numbers[1]).split('|')
  const last = gender === 'f' ? (female ?? male) : male
  return `${pick(names[gender], numbers[0])} ${last}`
}
