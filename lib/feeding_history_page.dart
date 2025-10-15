// lib/feeding_history_page.dart

import 'dart:io'; 
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart'; 
import 'package:image_picker/image_picker.dart'; 
import 'package:http/http.dart' as http; 

// --- CLOUDINARY CONFIGURATION (REQUIRED) ---
const String CLOUDINARY_CLOUD_NAME = 'dqqcziqbh'; 
const String CLOUDINARY_UPLOAD_PRESET = 'facilitator'; 
const String CLOUDINARY_API_URL =
    'https://api.cloudinary.com/v1_1/$CLOUDINARY_CLOUD_NAME/image/upload';
// ------------------------------------------

// Model for a Feeding Record
class FeedingRecord {
  final String id;
  final String bookingId; 
  final String petId;
  final String petName;
  final String foodBrand;
  final List<Map<String, String>> specificTimes; 
  final Timestamp scheduledAt;
  final String scheduledBy;
  final String? photoUrl; 

  FeedingRecord({
    required this.id,
    required this.bookingId,
    required this.petId,
    required this.petName,
    required this.foodBrand,
    required this.specificTimes,
    required this.scheduledAt,
    required this.scheduledBy,
    this.photoUrl,
  });

  // MODIFIED: No longer accepts the ownerName argument
  factory FeedingRecord.fromFirestore(DocumentSnapshot doc) {
    Map<String, dynamic> data = doc.data() as Map<String, dynamic>;

    List<Map<String, String>> parsedSpecificTimes = [];
    if (data['specificTimes'] is List) {
      for (var item in data['specificTimes']) {
        if (item is Map<String, dynamic>) {
          parsedSpecificTimes.add({
            'time': item['time']?.toString() ?? 'N/A',
            'grams': item['grams']?.toString() ?? 'N/A',
          });
        }
      }
    }

    return FeedingRecord(
      id: doc.id,
      bookingId: data['bookingId'] ?? 'N/A',
      petId: data['petId'] ?? 'N/A',
      petName: data['petName'] ?? 'N/A',
      foodBrand: data['foodBrand'] ?? 'N/A',
      specificTimes: parsedSpecificTimes,
      scheduledAt: data['scheduledAt'] is Timestamp
          ? data['scheduledAt'] as Timestamp
          : Timestamp.now(),
      scheduledBy: data['scheduledBy'] ?? 'N/A',
      photoUrl: data['photoUrl'] as String?, 
    );
  }
}

class FeedingHistoryPage extends StatefulWidget {
  const FeedingHistoryPage({super.key});

  @override
  State<FeedingHistoryPage> createState() => _FeedingHistoryPageState();
}

class _FeedingHistoryPageState extends State<FeedingHistoryPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ImagePicker _picker = ImagePicker();

  // MODIFIED STREAM FUNCTION: Loads feeding records efficiently without fetching owner name
  Stream<List<FeedingRecord>> _getFeedingHistoryStream() {
    return _firestore
        .collection('feedingHistory')
        .orderBy('scheduledAt', descending: true)
        .snapshots()
        .map((snapshot) { // Changed from asyncMap to simple map for efficiency
      if (snapshot.docs.isEmpty) return [];

      // Map the document snapshots to FeedingRecord objects directly
      return snapshot.docs.map((doc) {
        // Call the factory without passing ownerName
        return FeedingRecord.fromFirestore(doc);
      }).toList();
    });
  }

  // Function to handle photo upload to Cloudinary and Firestore update (NO CHANGE)
  Future<void> _uploadPhoto(FeedingRecord record, ImageSource source) async { 
    final XFile? pickedFile = await _picker.pickImage(source: source);

    if (pickedFile == null) {
      return;
    }

    File imageFile = File(pickedFile.path);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(record.photoUrl != null ? 'Changing photo...' : 'Uploading photo to Cloudinary...')),
      );
    }

    try {
      // 1. Upload to Cloudinary using http.MultipartRequest
      var request = http.MultipartRequest('POST', Uri.parse(CLOUDINARY_API_URL));
      request.fields['upload_preset'] = CLOUDINARY_UPLOAD_PRESET;

      // Attach the image file
      request.files.add(
        await http.MultipartFile.fromPath(
          'file', // The field name for the file in Cloudinary API
          imageFile.path,
        ),
      );

      var response = await request.send();
      var responseBody = await response.stream.bytesToString();

      if (response.statusCode != 200) {
        // If the upload fails, throw an error with details
        throw Exception(
            'Cloudinary upload failed: ${response.statusCode} - $responseBody');
      }

      // 2. Parse the Cloudinary response
      var data = json.decode(responseBody);
      String downloadURL = data['secure_url'];
      
      // 3. Update the existing feedingHistory document
      await _firestore
          .collection('feedingHistory')
          .doc(record.id) 
          .update({'photoUrl': downloadURL}); // UPDATE photoUrl field

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo uploaded and saved!')),
        );
      }
    } catch (e) {
      print('Error uploading photo: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to upload photo: ${e.toString()}')),
        );
      }
    }
  }

  // Function to remove the photo (NO CHANGE)
  Future<void> _removePhoto(FeedingRecord record) async {
    if (record.photoUrl == null) return; 

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Removing photo...')),
      );
    }

    try {
      // 1. Remove photoUrl field from the existing feedingHistory document
      await _firestore
          .collection('feedingHistory')
          .doc(record.id)
          .update({'photoUrl': FieldValue.delete()}); // Use FieldValue.delete()

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo successfully removed!')),
        );
      }
    } catch (e) {
      print('Error removing photo: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove photo: ${e.toString()}')),
        );
      }
    }
  }
  
  // Function to show upload/change/remove options (NO CHANGE)
  void _showImageOptions(FeedingRecord record) {
    showModalBottomSheet(
      context: context,
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Option to Upload/Change from Gallery
              ListTile(
                leading: Icon(
                  record.photoUrl != null ? Icons.photo_library : Icons.camera_alt,
                  color: record.photoUrl != null ? Colors.orange : Colors.blue,
                ),
                title: Text(record.photoUrl != null ? 'Change Photo (Gallery)' : 'Upload Photo (Gallery)'),
                onTap: () {
                  Navigator.pop(context); // Close the bottom sheet
                  _uploadPhoto(record, ImageSource.gallery); // Pass ImageSource
                },
              ),
              // Option to Upload/Change from Camera
              ListTile(
                leading: Icon(
                  Icons.camera_alt,
                  color: record.photoUrl != null ? Colors.orange : Colors.blue,
                ),
                title: Text(record.photoUrl != null ? 'Change Photo (Camera)' : 'Take Photo (Camera)'),
                onTap: () {
                  Navigator.pop(context); // Close the bottom sheet
                  _uploadPhoto(record, ImageSource.camera); // Pass ImageSource
                },
              ),
              
              // Option to Remove (only if photo exists)
              if (record.photoUrl != null)
                ListTile(
                  leading: const Icon(Icons.delete_forever, color: Colors.red),
                  title: const Text('Remove Photo'),
                  onTap: () {
                    Navigator.pop(context); // Close the bottom sheet
                    _removePhoto(record);
                  },
                ),
              
              const Divider(height: 1),
              
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Cancel'),
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        );
      },
    );
  }


  // Helper widget to build information rows with consistent styling (NO CHANGE)
  Widget _buildInfoRow(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
    double labelSize = 14,
    double valueSize = 16,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 2.0,
      ), 
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[600]), 
          const SizedBox(width: 8), 
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: labelSize,
                    color: Colors.grey[700],
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: valueSize,
                    color: valueColor ?? Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Helper for Section Titles (NO CHANGE)
  Widget _buildSectionTitle(
    String title, {
    Color color = Colors.deepPurple,
    double fontSize = 18,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 10.0,
      ), 
      child: Text(
        title,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  // Function to show all details in a bottom sheet (MODIFIED)
  void _showFeedingRecordDetails(BuildContext context, FeedingRecord record) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true, 
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.8, 
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, controller) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.all(20.0),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 5, 
                      margin: const EdgeInsets.only(bottom: 15),
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                  Text(
                    'Feeding Record Details',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20), 
                  
                  // MODIFIED: Photo Management Section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _buildSectionTitle(
                        'Feeding Photo',
                        color: Colors.purple,
                        fontSize: 16,
                      ),
                      // NEW: IconButton to manage photo (Upload/Change/Remove)
                      IconButton(
                        icon: Icon(
                          record.photoUrl != null ? Icons.edit : Icons.add_a_photo,
                          color: Theme.of(context).colorScheme.primary,
                          size: 28,
                        ),
                        tooltip: record.photoUrl != null ? 'Change or Remove Photo' : 'Upload Photo',
                        onPressed: () {
                          // Close the detail sheet so the _showImageOptions bottom sheet can be shown clearly
                          Navigator.pop(context); 
                          // Call the existing photo management modal
                          _showImageOptions(record);
                        },
                      ),
                    ],
                  ),

                  // Display Photo in the details sheet if available 
                  if (record.photoUrl != null && record.photoUrl!.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 15.0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(15),
                              child: Image.network(
                                record.photoUrl!,
                                height: 250,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) {
                                  return const Text('Failed to load image');
                                },
                              ),
                            ),
                          ),
                        ),
                        const Divider(height: 30, thickness: 1),
                      ],
                    ),
                  
                  // Original Booking & Pet Info section starts here
                  _buildSectionTitle(
                    'Booking & Pet Info',
                    color: Colors.blueAccent,
                    fontSize: 16,
                  ),
                  _buildInfoRow(
                    Icons.confirmation_num,
                    'Booking ID',
                    record.bookingId,
                    labelSize: 13,
                    valueSize: 14,
                  ),
                  _buildInfoRow(
                    Icons.pets,
                    'Pet Name',
                    record.petName,
                    labelSize: 13,
                    valueSize: 14,
                  ),
                  _buildInfoRow(
                    Icons.fingerprint,
                    'Pet ID',
                    record.petId,
                    labelSize: 13,
                    valueSize: 14,
                  ),
                  const Divider(height: 30, thickness: 1),
                  _buildSectionTitle(
                    'Feeding Specifics',
                    color: Colors.deepOrange,
                    fontSize: 16,
                  ),
                  _buildInfoRow(
                    Icons.fastfood,
                    'Food Brand',
                    record.foodBrand,
                    labelSize: 13,
                    valueSize: 14,
                  ),
                  _buildInfoRow(
                    Icons.schedule,
                    'Scheduled At',
                    DateFormat('MMM dd, yyyy HH:mm a').format(
                      record.scheduledAt.toDate().toLocal(),
                    ),
                    labelSize: 13,
                    valueSize: 14,
                  ),
                  const Divider(height: 30, thickness: 1),
                  _buildSectionTitle(
                    'Specific Feeding Times',
                    color: Colors.green,
                    fontSize: 16,
                  ),
                  ...record.specificTimes.map((time) {
                    return Padding(
                      padding: const EdgeInsets.only(left: 10.0, bottom: 8.0),
                      child: _buildInfoRow(
                        Icons.access_time_filled,
                        'Time: ${time['time']}',
                        'Amount: ${time['grams']} grams',
                        labelSize: 13,
                        valueSize: 14,
                        valueColor: Colors.black54,
                      ),
                    );
                  }).toList(),
                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Feeding History'),
        backgroundColor: Colors.teal.shade700,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<FeedingRecord>>(
              stream: _getFeedingHistoryStream(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                // Handle stream errors
                if (snapshot.hasError) {
                   return Center(
                       child: Padding(
                         padding: const EdgeInsets.all(20.0),
                         child: Text(
                           'Error loading feeding records: ${snapshot.error}', 
                           style: TextStyle(color: Colors.red, fontSize: 16)
                         ),
                       )
                   );
                }
                if (!snapshot.hasData || snapshot.data!.isEmpty) {
                  return const Center(
                    child: Text('No feeding records found.', style: TextStyle(fontSize: 16)),
                  );
                }
                final records = snapshot.data!;
                return ListView.builder(
                  padding: const EdgeInsets.all(8.0),
                  itemCount: records.length,
                  itemBuilder: (context, index) {
                    final record = records[index];
                    return Card(
                      elevation: 4,
                      margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      child: InkWell(
                        onTap: () => _showFeedingRecordDetails(context, record),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Row(
                            children: [
                              Icon(Icons.pets, color: Colors.teal.shade700, size: 30),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      record.petName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                        color: Colors.black87,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    _buildInfoRow(
                                      Icons.access_time,
                                      'Time',
                                      DateFormat('MMM dd, yyyy HH:mm a').format(
                                        record.scheduledAt.toDate().toLocal(),
                                      ),
                                      labelSize: 13,
                                      valueSize: 15,
                                    ),
                                    const SizedBox(height: 10),
                                    // Photo status indicator
                                    Align(
                                      alignment: Alignment.bottomRight,
                                      child: Text(
                                        record.photoUrl != null
                                            ? 'Photo uploaded'
                                            : 'No photo uploaded',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: record.photoUrl != null ? Colors.green.shade700 : Colors.red.shade700,
                                          fontStyle: FontStyle.italic,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Photo Management Icon (now only handles Upload/Change/Remove)
                              IconButton(
                                icon: Icon(
                                  // Use camera icon for action, regardless of status
                                  record.photoUrl != null
                                      ? Icons.photo_library // Suggests managing existing photo
                                      : Icons.camera_alt, // Suggests taking/adding a photo
                                  color: record.photoUrl != null
                                      ? Colors.blueGrey.shade700 // Subtle for management
                                      : Colors.blue.shade700, // Clear call to action
                                  size: 30,
                                ),
                                // MODIFIED: Always calls _showImageOptions for management
                                onPressed: () => _showImageOptions(record),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}